-- Vocabulaire : contenu commun (mots, sens, exemples) et vocabulaire personnel.

create type public.word_class as enum (
  'verb', 'noun', 'adjective', 'adverb', 'preposition', 'pronoun', 'determiner',
  'conjunction', 'interjection', 'number', 'other'
);
create type public.word_kind as enum ('word', 'expression', 'phrasal_verb');
create type public.word_register as enum ('neutral', 'informal', 'formal', 'professional');

-- Provenance de chaque donnée (corpus, dictionnaire, rédaction) et sa licence.
create table public.vocabulary_sources (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  version text not null default '',
  url text,
  license text not null,
  description text,
  created_at timestamptz not null default now(),
  unique (name, version)
);

create table public.vocabulary_categories (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique check (slug ~ '^[a-z0-9-]+$'),
  label_fr text not null,
  position smallint not null default 0
);

-- owner_id nul : mot du catalogue commun. Sinon : mot personnel, privé.
create table public.vocabulary_words (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid references public.profiles (id) on delete cascade,
  lemma text not null check (char_length(lemma) between 1 and 80),
  word_class public.word_class not null,
  kind public.word_kind not null default 'word',
  family_id uuid references public.vocabulary_words (id) on delete set null,
  cefr_level public.cefr_level,
  register public.word_register not null default 'neutral',
  -- Ordre d'apprentissage : fréquence réelle corrigée de l'utilité pédagogique.
  learning_rank integer check (learning_rank > 0),
  status public.content_status not null default 'draft',
  version integer not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
-- Pas de doublon, ni entre niveaux, ni dans la liste d'un utilisateur.
create unique index vocabulary_words_no_duplicate
  on public.vocabulary_words (lower(lemma), word_class, owner_id) nulls not distinct;
create index vocabulary_words_browse
  on public.vocabulary_words (cefr_level, word_class, learning_rank) where status = 'published';
create index vocabulary_words_owner on public.vocabulary_words (owner_id) where owner_id is not null;
create index vocabulary_words_family on public.vocabulary_words (family_id);

create table public.vocabulary_word_categories (
  word_id uuid not null references public.vocabulary_words (id) on delete cascade,
  category_id uuid not null references public.vocabulary_categories (id) on delete cascade,
  primary key (word_id, category_id)
);
create index vocabulary_word_categories_category on public.vocabulary_word_categories (category_id);

create table public.vocabulary_pronunciations (
  id uuid primary key default gen_random_uuid(),
  word_id uuid not null references public.vocabulary_words (id) on delete cascade,
  accent public.english_accent not null,
  ipa text not null,
  spelling text, -- orthographe propre à cette variante (colour / color)
  audio_path text, -- fichier dans Supabase Storage
  source_id uuid references public.vocabulary_sources (id),
  unique (word_id, accent)
);

-- Fréquences mesurées : une ligne par corpus, toujours avec sa source.
create table public.vocabulary_frequencies (
  word_id uuid not null references public.vocabulary_words (id) on delete cascade,
  source_id uuid not null references public.vocabulary_sources (id),
  rank integer check (rank > 0),
  per_million numeric(12, 4) check (per_million >= 0),
  primary key (word_id, source_id),
  check (rank is not null or per_million is not null)
);

create table public.vocabulary_senses (
  id uuid primary key default gen_random_uuid(),
  word_id uuid not null references public.vocabulary_words (id) on delete cascade,
  position smallint not null default 1 check (position > 0),
  translation_fr text not null,
  alternative_translations text[] not null default '{}',
  definition_en text not null,
  explanation_fr text not null,
  usage_fr text not null, -- situation, fonction, position dans la phrase
  grammar_fr text,
  common_mistakes_fr text,
  regions public.english_accent[] not null default '{}', -- vide : partout
  source_id uuid references public.vocabulary_sources (id),
  unique (word_id, position)
);

create table public.vocabulary_examples (
  id uuid primary key default gen_random_uuid(),
  sense_id uuid not null references public.vocabulary_senses (id) on delete cascade,
  position smallint not null default 1 check (position > 0),
  text_en text not null,
  text_fr text not null,
  source_id uuid references public.vocabulary_sources (id),
  unique (sense_id, position)
);

create table public.word_associations (
  id uuid primary key default gen_random_uuid(),
  sense_id uuid not null references public.vocabulary_senses (id) on delete cascade,
  kind text not null check (kind in ('collocation', 'synonym', 'antonym', 'expression')),
  text_en text not null,
  text_fr text,
  related_word_id uuid references public.vocabulary_words (id) on delete set null,
  unique (sense_id, kind, text_en)
);
create index word_associations_related on public.word_associations (related_word_id);

-- Une fiche incomplète ne peut pas être publiée.
create function private.word_missing_fields(target uuid) returns text[]
language sql stable set search_path = '' as $$
  select array_remove(array[
    case when w.cefr_level is null then 'niveau' end,
    case when w.learning_rank is null then 'rang' end,
    case when not exists (
      select 1 from public.vocabulary_frequencies f where f.word_id = w.id
    ) then 'fréquence sourcée' end,
    case when not exists (
      select 1 from public.vocabulary_pronunciations p where p.word_id = w.id
    ) then 'prononciation' end,
    case when not exists (
      select 1 from public.vocabulary_senses s where s.word_id = w.id
    ) then 'sens' end,
    case when exists (
      select 1 from public.vocabulary_senses s
      where s.word_id = w.id
        and not exists (select 1 from public.vocabulary_examples e where e.sense_id = s.id)
    ) then 'exemple' end,
    case when not exists (
      select 1 from public.word_associations a
      join public.vocabulary_senses s on s.id = a.sense_id where s.word_id = w.id
    ) then 'associations' end
  ], null)
  from public.vocabulary_words w where w.id = target
$$;

create function private.check_word_publishable() returns trigger
language plpgsql set search_path = '' as $$
declare missing text[];
begin
  if new.status = 'published' and new.owner_id is null then
    missing := private.word_missing_fields(new.id);
    if cardinality(missing) > 0 then
      raise exception 'Fiche incomplète pour « % » : %', new.lemma, array_to_string(missing, ', ')
        using errcode = '23514';
    end if;
  end if;
  return null;
end $$;

-- Contrôle différé : une fiche et ses sens peuvent être importés ensemble.
create constraint trigger vocabulary_words_publishable
  after insert or update on public.vocabulary_words
  deferrable initially deferred
  for each row execute function private.check_word_publishable();
create trigger vocabulary_words_updated_at before update on public.vocabulary_words
  for each row execute function private.set_updated_at();

-- Vocabulaire d'un utilisateur -----------------------------------------------

create table public.user_vocabulary (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  word_id uuid not null references public.vocabulary_words (id) on delete cascade,
  status text not null default 'learning' check (status in ('learning', 'acquired', 'suspended')),
  origin text not null default 'catalog' check (origin in ('catalog', 'personal', 'conversation')),
  note text check (char_length(note) <= 500),
  started_at timestamptz not null default now(),
  acquired_at timestamptz,
  updated_at timestamptz not null default now(),
  unique (user_id, word_id),
  unique (id, user_id)
);
create index user_vocabulary_status on public.user_vocabulary (user_id, status);
create index user_vocabulary_word on public.user_vocabulary (word_id);
create trigger user_vocabulary_updated_at before update on public.user_vocabulary
  for each row execute function private.set_updated_at();

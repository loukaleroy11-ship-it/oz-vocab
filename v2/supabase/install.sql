-- Fichier généré par « npm run content:build ». Ne pas modifier à la main.
do $guard$
begin
  if to_regclass('public.profiles') is not null then
    raise exception 'Base déjà installée : rien à refaire.';
  end if;
end $guard$;
-- Fondations : types partagés, comptes, préférences, rôles.
-- La table « users » du cahier des charges est auth.users, gérée par Supabase Auth.

-- Par défaut, rien n'est accessible depuis l'API : chaque migration accorde
-- explicitement les droits nécessaires, puis RLS filtre les lignes.
alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke all on sequences from anon, authenticated;
alter default privileges in schema public revoke all on functions from anon, authenticated;
alter default privileges revoke execute on functions from public;

-- Fonctions internes : schéma non exposé par l'API.
create schema if not exists private;
revoke all on schema private from public;
grant usage on schema private to authenticated, service_role;

create type public.cefr_level as enum ('A1', 'A2', 'B1', 'B2', 'C1', 'C2');
create type public.skill as enum (
  'vocabulary', 'grammar', 'listening', 'reading', 'speaking', 'writing'
);
create type public.english_accent as enum ('en-GB', 'en-US', 'en-AU');
create type public.content_status as enum ('draft', 'in_review', 'published', 'archived');

create function private.set_updated_at() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.updated_at := now();
  return new;
end $$;

-- Profil ---------------------------------------------------------------------

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text check (char_length(display_name) between 1 and 60),
  native_language text not null default 'fr' check (native_language ~ '^[a-z]{2}$'),
  learning_reason text check (
    learning_reason in ('travel', 'work', 'studies', 'relocation', 'culture', 'other')
  ),
  interests text[] not null default '{}' check (cardinality(interests) <= 12),
  timezone text not null default 'Europe/Paris',
  onboarded_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.user_preferences (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  theme text not null default 'system' check (theme in ('system', 'light', 'dark')),
  accent public.english_accent not null default 'en-GB',
  daily_minutes smallint not null default 15 check (daily_minutes between 5 and 180),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Le fuseau sert à calculer les journées et les séries : il doit être valide.
create function private.check_timezone() returns trigger
language plpgsql set search_path = '' as $$
begin
  perform now() at time zone new.timezone;
  return new;
exception when invalid_parameter_value then
  raise exception 'Fuseau horaire inconnu' using errcode = '22023';
end $$;

create trigger profiles_timezone before insert or update of timezone on public.profiles
  for each row execute function private.check_timezone();
create trigger profiles_updated_at before update on public.profiles
  for each row execute function private.set_updated_at();
create trigger user_preferences_updated_at before update on public.user_preferences
  for each row execute function private.set_updated_at();

-- Rôles : table séparée, jamais modifiable depuis l'API, pour qu'un utilisateur
-- ne puisse pas se nommer administrateur en modifiant son profil.
create table public.user_roles (
  user_id uuid not null references public.profiles (id) on delete cascade,
  role text not null check (role in ('admin', 'editor')),
  created_at timestamptz not null default now(),
  primary key (user_id, role)
);

create function private.can_edit_content() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.user_roles
    where user_id = (select auth.uid()) and role in ('admin', 'editor')
  )
$$;
grant execute on function private.can_edit_content() to authenticated;

-- Création automatique du profil à l'inscription.
create function private.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, display_name)
  values (
    new.id,
    nullif(left(btrim(coalesce(new.raw_user_meta_data ->> 'display_name', '')), 60), '')
  );
  insert into public.user_preferences (user_id) values (new.id);
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function private.handle_new_user();

-- Suppression du compte par son propriétaire : toutes les tables personnelles
-- dépendent de profiles avec « on delete cascade ».
create function public.delete_own_account() returns void
language plpgsql security definer set search_path = '' as $$
begin
  if (select auth.uid()) is null then
    raise exception 'Connexion requise' using errcode = '42501';
  end if;
  delete from auth.users where id = (select auth.uid());
end $$;
grant execute on function public.delete_own_account() to authenticated;

-- Droits et RLS --------------------------------------------------------------

alter table public.profiles enable row level security;
alter table public.user_preferences enable row level security;
alter table public.user_roles enable row level security;

grant select on public.profiles, public.user_preferences, public.user_roles to authenticated;
grant update (display_name, native_language, learning_reason, interests, timezone, onboarded_at)
  on public.profiles to authenticated;
grant update (theme, accent, daily_minutes) on public.user_preferences to authenticated;
grant all on public.profiles, public.user_preferences, public.user_roles to service_role;

create policy "lire son profil" on public.profiles for select to authenticated
  using (id = (select auth.uid()));
create policy "modifier son profil" on public.profiles for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));
create policy "lire ses preferences" on public.user_preferences for select to authenticated
  using (user_id = (select auth.uid()));
create policy "modifier ses preferences" on public.user_preferences for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy "lire ses roles" on public.user_roles for select to authenticated
  using (user_id = (select auth.uid()));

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

-- Révision espacée. Les écritures passeront par une fonction serveur (phase 4) :
-- la progression n'est jamais modifiable directement depuis le navigateur.

create type public.review_rating as enum ('again', 'hard', 'good', 'easy');

create table public.review_sessions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  planned_count smallint not null check (planned_count between 1 and 100),
  started_at timestamptz not null default now(),
  completed_at timestamptz check (completed_at >= started_at),
  duration_seconds integer check (duration_seconds >= 0),
  unique (id, user_id)
);
create index review_sessions_user on public.review_sessions (user_id, started_at desc);

-- État courant de l'algorithme pour chaque mot suivi.
create table public.review_schedule (
  user_vocabulary_id uuid primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  phase text not null default 'initial' check (phase in ('initial', 'adaptive', 'relearning')),
  initial_step smallint not null default 0 check (initial_step between 0 and 3), -- J1, J3, J7, J21
  stability double precision check (stability > 0),
  difficulty double precision check (difficulty between 1 and 10),
  repetitions integer not null default 0 check (repetitions >= 0),
  lapses integer not null default 0 check (lapses >= 0),
  due_at timestamptz not null,
  last_reviewed_at timestamptz,
  algorithm text not null,
  updated_at timestamptz not null default now(),
  foreign key (user_vocabulary_id, user_id)
    references public.user_vocabulary (id, user_id) on delete cascade
);
create index review_schedule_due on public.review_schedule (user_id, due_at);
create trigger review_schedule_updated_at before update on public.review_schedule
  for each row execute function private.set_updated_at();

create table public.review_history (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  user_vocabulary_id uuid not null,
  session_id uuid,
  -- Identifiant créé sur l'appareil : une révision renvoyée deux fois compte une fois.
  client_operation_id uuid not null,
  rating public.review_rating not null,
  exercise_type text not null,
  answered_correctly boolean,
  response_ms integer check (response_ms >= 0),
  due_before timestamptz,
  due_after timestamptz not null,
  stability_after double precision,
  difficulty_after double precision,
  reviewed_at timestamptz not null,
  created_at timestamptz not null default now(),
  unique (user_id, client_operation_id),
  foreign key (user_vocabulary_id, user_id)
    references public.user_vocabulary (id, user_id) on delete cascade,
  foreign key (session_id, user_id)
    references public.review_sessions (id, user_id) on delete cascade
);
create index review_history_user on public.review_history (user_id, reviewed_at desc);
create index review_history_word on public.review_history (user_vocabulary_id, reviewed_at desc);
create index review_history_session on public.review_history (session_id);

-- Grammaire, exercices, ressources d'écoute et de lecture.

create table public.grammar_lessons (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique check (slug ~ '^[a-z0-9-]+$'),
  title_fr text not null,
  title_en text not null,
  cefr_level public.cefr_level not null,
  topic text not null check (topic in ('tense', 'structure', 'modal', 'style')),
  position smallint not null default 0,
  content jsonb not null check (jsonb_typeof(content) = 'object'),
  status public.content_status not null default 'draft',
  version integer not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.grammar_exercises (
  id uuid primary key default gen_random_uuid(),
  lesson_id uuid not null references public.grammar_lessons (id) on delete cascade,
  type text not null,
  difficulty smallint not null check (difficulty between 1 and 5),
  position smallint not null default 0,
  prompt jsonb not null,
  answer_key jsonb not null,
  explanation_fr text not null,
  status public.content_status not null default 'draft'
);
create index grammar_exercises_lesson on public.grammar_exercises (lesson_id, position);

create table public.grammar_attempts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  exercise_id uuid not null references public.grammar_exercises (id) on delete cascade,
  client_operation_id uuid not null,
  answer jsonb not null,
  is_correct boolean not null,
  attempted_at timestamptz not null default now(),
  unique (user_id, client_operation_id)
);
create index grammar_attempts_user on public.grammar_attempts (user_id, attempted_at desc);
create index grammar_attempts_exercise on public.grammar_attempts (exercise_id);

create table public.irregular_verbs (
  id uuid primary key default gen_random_uuid(),
  word_id uuid references public.vocabulary_words (id) on delete set null,
  base_form text not null unique,
  past_simple text[] not null check (cardinality(past_simple) > 0),
  past_participle text[] not null check (cardinality(past_participle) > 0),
  translation_fr text not null,
  cefr_level public.cefr_level,
  status public.content_status not null default 'draft'
);
create index irregular_verbs_word on public.irregular_verbs (word_id);

create table public.listening_resources (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  cefr_level public.cefr_level not null,
  accent public.english_accent not null,
  format text not null check (format in ('dialogue', 'monologue', 'dictation')),
  audio_path text,
  duration_seconds integer check (duration_seconds > 0),
  transcript jsonb not null,
  source_id uuid references public.vocabulary_sources (id),
  status public.content_status not null default 'draft',
  version integer not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.reading_resources (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  cefr_level public.cefr_level not null,
  format text not null check (format in ('article', 'story', 'dialogue', 'informative', 'daily_life')),
  body text not null,
  source_id uuid references public.vocabulary_sources (id),
  status public.content_status not null default 'draft',
  version integer not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.exercises (
  id uuid primary key default gen_random_uuid(),
  skill public.skill not null,
  type text not null,
  cefr_level public.cefr_level not null,
  listening_resource_id uuid references public.listening_resources (id) on delete cascade,
  reading_resource_id uuid references public.reading_resources (id) on delete cascade,
  prompt jsonb not null,
  answer_key jsonb,
  explanation_fr text,
  generated_by_ai boolean not null default false,
  status public.content_status not null default 'draft',
  created_at timestamptz not null default now(),
  check (num_nonnulls(listening_resource_id, reading_resource_id) <= 1)
);
create index exercises_browse on public.exercises (skill, cefr_level) where status = 'published';
create index exercises_listening on public.exercises (listening_resource_id);
create index exercises_reading on public.exercises (reading_resource_id);

create table public.exercise_attempts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  exercise_id uuid not null references public.exercises (id) on delete cascade,
  client_operation_id uuid not null,
  answer jsonb not null,
  score numeric(4, 3) check (score between 0 and 1),
  attempted_at timestamptz not null default now(),
  unique (user_id, client_operation_id)
);
create index exercise_attempts_user on public.exercise_attempts (user_id, attempted_at desc);
create index exercise_attempts_exercise on public.exercise_attempts (exercise_id);

create trigger grammar_lessons_updated_at before update on public.grammar_lessons
  for each row execute function private.set_updated_at();
create trigger listening_resources_updated_at before update on public.listening_resources
  for each row execute function private.set_updated_at();
create trigger reading_resources_updated_at before update on public.reading_resources
  for each row execute function private.set_updated_at();

-- Test de positionnement et niveau estimé par compétence.

create table public.placement_tests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  status text not null default 'in_progress' check (status in ('in_progress', 'completed', 'abandoned')),
  started_at timestamptz not null default now(),
  completed_at timestamptz,
  unique (id, user_id),
  check ((status = 'completed') = (completed_at is not null))
);
-- Un seul test en cours à la fois.
create unique index placement_tests_one_open
  on public.placement_tests (user_id) where status = 'in_progress';
create index placement_tests_user on public.placement_tests (user_id, started_at desc);

create table public.placement_test_questions (
  id uuid primary key default gen_random_uuid(),
  skill public.skill not null,
  cefr_level public.cefr_level not null,
  type text not null,
  prompt jsonb not null,
  answer_key jsonb, -- jamais lisible par l'utilisateur : la correction se fait sur le serveur
  status public.content_status not null default 'draft',
  created_at timestamptz not null default now()
);
create index placement_test_questions_pick
  on public.placement_test_questions (skill, cefr_level) where status = 'published';

create table public.placement_test_answers (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  test_id uuid not null,
  question_id uuid not null references public.placement_test_questions (id),
  answer jsonb not null,
  score numeric(4, 3) check (score between 0 and 1),
  answered_at timestamptz not null default now(),
  unique (test_id, question_id),
  foreign key (test_id, user_id) references public.placement_tests (id, user_id) on delete cascade
);
create index placement_test_answers_user on public.placement_test_answers (user_id);
create index placement_test_answers_question on public.placement_test_answers (question_id);

-- Historique des estimations : le niveau actuel est la ligne la plus récente.
create table public.skill_assessments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  skill public.skill not null,
  cefr_level public.cefr_level not null,
  confidence numeric(4, 3) not null check (confidence between 0 and 1),
  origin text not null check (origin in ('placement', 'periodic_test', 'practice')),
  placement_test_id uuid,
  evidence jsonb not null, -- résultats enregistrés qui justifient cette estimation
  assessed_at timestamptz not null default now(),
  foreign key (placement_test_id, user_id)
    references public.placement_tests (id, user_id) on delete cascade
);
create index skill_assessments_latest
  on public.skill_assessments (user_id, skill, assessed_at desc);
create index skill_assessments_test on public.skill_assessments (placement_test_id);

-- Professeur IA : conversations, erreurs récurrentes, contexte, coûts.
-- Aucun enregistrement vocal n'est stocké : seule la transcription est gardée.

create table public.ai_conversations (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  mode text not null check (mode in ('listening', 'reading', 'speaking', 'writing')),
  title text check (char_length(title) <= 120),
  scenario text,
  summary text, -- résumé envoyé à l'IA à la place de tout l'historique
  started_at timestamptz not null default now(),
  ended_at timestamptz,
  unique (id, user_id)
);
create index ai_conversations_user on public.ai_conversations (user_id, started_at desc);

create table public.ai_messages (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  conversation_id uuid not null,
  role text not null check (role in ('learner', 'tutor')),
  content text not null check (char_length(content) <= 20000),
  created_at timestamptz not null default now(),
  foreign key (conversation_id, user_id)
    references public.ai_conversations (id, user_id) on delete cascade
);
create index ai_messages_conversation on public.ai_messages (conversation_id, created_at);
create index ai_messages_user on public.ai_messages (user_id);

create table public.ai_feedback (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  conversation_id uuid not null unique,
  strengths jsonb not null default '[]',
  key_mistakes jsonb not null default '[]',
  useful_expressions jsonb not null default '[]',
  words_to_learn jsonb not null default '[]',
  recommendation text,
  created_at timestamptz not null default now(),
  foreign key (conversation_id, user_id)
    references public.ai_conversations (id, user_id) on delete cascade
);
create index ai_feedback_user on public.ai_feedback (user_id);

create table public.recurring_mistakes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  code text not null, -- ex. past-simple-irregular
  severity text not null check (severity in ('minor', 'meaning', 'structural')),
  occurrences integer not null default 1 check (occurrences > 0),
  last_example text check (char_length(last_example) <= 500),
  first_seen_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  last_corrected_at timestamptz,
  resolved_at timestamptz,
  unique (user_id, code)
);

create table public.ai_learning_context (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  summary text not null default '' check (char_length(summary) <= 4000),
  focus jsonb not null default '{}',
  updated_at timestamptz not null default now()
);
create trigger ai_learning_context_updated_at before update on public.ai_learning_context
  for each row execute function private.set_updated_at();

-- Consommation par appel : base des limites par utilisateur et du suivi des coûts.
create table public.ai_usage (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  purpose text not null,
  provider text not null,
  model text not null,
  input_units integer not null default 0 check (input_units >= 0),
  output_units integer not null default 0 check (output_units >= 0),
  cost_usd numeric(12, 6) not null default 0 check (cost_usd >= 0),
  status text not null check (status in ('succeeded', 'failed')),
  created_at timestamptz not null default now()
);
create index ai_usage_user on public.ai_usage (user_id, created_at desc);

-- Objectifs, activité, statistiques, synchronisation hors connexion, versions du contenu.

create table public.learning_goals (
  user_id uuid not null references public.profiles (id) on delete cascade,
  kind text not null check (kind in (
    'new_words', 'review_sessions', 'conversation_minutes', 'reading_minutes', 'grammar_minutes'
  )),
  target smallint not null check (target between 1 and 180),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, kind)
);
create trigger learning_goals_updated_at before update on public.learning_goals
  for each row execute function private.set_updated_at();

-- Une ligne par jour local de l'utilisateur, alimentée par le serveur uniquement.
create table public.daily_activity (
  user_id uuid not null references public.profiles (id) on delete cascade,
  day date not null,
  sessions integer not null default 0 check (sessions >= 0),
  study_seconds integer not null default 0 check (study_seconds >= 0),
  new_words integer not null default 0 check (new_words >= 0),
  reviews integer not null default 0 check (reviews >= 0),
  review_sessions integer not null default 0 check (review_sessions >= 0),
  conversation_seconds integer not null default 0 check (conversation_seconds >= 0),
  reading_seconds integer not null default 0 check (reading_seconds >= 0),
  grammar_seconds integer not null default 0 check (grammar_seconds >= 0),
  updated_at timestamptz not null default now(),
  primary key (user_id, day)
);
create trigger daily_activity_updated_at before update on public.daily_activity
  for each row execute function private.set_updated_at();

create table public.achievements (
  user_id uuid not null references public.profiles (id) on delete cascade,
  code text not null,
  achieved_at timestamptz not null default now(),
  primary key (user_id, code)
);

-- Journal des opérations reçues des appareils : évite les doublons au retour en ligne.
create table public.offline_sync_queue (
  user_id uuid not null references public.profiles (id) on delete cascade,
  client_operation_id uuid not null,
  operation text not null,
  payload jsonb not null,
  status text not null default 'pending' check (status in ('pending', 'applied', 'rejected')),
  error text,
  client_created_at timestamptz not null,
  received_at timestamptz not null default now(),
  applied_at timestamptz,
  primary key (user_id, client_operation_id)
);

create table public.user_downloaded_content (
  user_id uuid not null references public.profiles (id) on delete cascade,
  device_id uuid not null,
  content_type text not null check (content_type in ('word', 'lesson', 'reading', 'listening')),
  content_id uuid not null,
  content_version integer not null,
  downloaded_at timestamptz not null default now(),
  primary key (user_id, device_id, content_type, content_id)
);

-- user_statistics est une vue : les chiffres sont toujours calculés à partir des
-- données enregistrées et ne peuvent pas s'en écarter. security_invoker applique RLS.
create view public.user_statistics with (security_invoker = true) as
with today as (
  select id as user_id, (now() at time zone timezone)::date as day from public.profiles
),
active_days as (
  select a.user_id, a.day,
    a.day - (row_number() over (partition by a.user_id order by a.day))::integer as run
  from public.daily_activity a where a.sessions > 0
),
runs as (
  select user_id, max(day) as last_day, count(*) as length from active_days group by user_id, run
)
select
  t.user_id,
  t.day as today,
  (select count(*) from public.user_vocabulary v
    where v.user_id = t.user_id and v.status = 'learning') as words_learning,
  (select count(*) from public.user_vocabulary v
    where v.user_id = t.user_id and v.status = 'acquired') as words_acquired,
  (select count(*) from public.review_schedule r
    join public.user_vocabulary v on v.id = r.user_vocabulary_id
    where r.user_id = t.user_id and r.due_at <= now() and v.status <> 'suspended') as words_due,
  (select coalesce(sum(a.sessions), 0) from public.daily_activity a
    where a.user_id = t.user_id) as total_sessions,
  (select coalesce(sum(a.study_seconds), 0) from public.daily_activity a
    where a.user_id = t.user_id) as total_study_seconds,
  -- La série reste en vie jusqu'à la fin de la journée en cours.
  coalesce((select r.length from runs r
    where r.user_id = t.user_id and r.last_day >= t.day - 1
    order by r.last_day desc limit 1), 0) as current_streak
from today t;

-- Versionnement du contenu pédagogique ----------------------------------------

create table public.content_revisions (
  id bigint generated always as identity primary key,
  table_name text not null,
  content_id uuid not null,
  version integer not null,
  snapshot jsonb not null,
  changed_by uuid references public.profiles (id) on delete set null,
  changed_at timestamptz not null default now(),
  unique (table_name, content_id, version)
);
create index content_revisions_author on public.content_revisions (changed_by);

-- Avant chaque modification, l'ancienne version est archivée.
create function private.archive_content() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if to_jsonb(new) - 'updated_at' - 'version' = to_jsonb(old) - 'updated_at' - 'version' then
    new.version := old.version;
    return new;
  end if;
  insert into public.content_revisions (table_name, content_id, version, snapshot, changed_by)
  values (tg_table_name, old.id, old.version, to_jsonb(old), (select auth.uid()));
  new.version := old.version + 1;
  return new;
end $$;

create trigger vocabulary_words_archive before update on public.vocabulary_words
  for each row when (old.owner_id is null) execute function private.archive_content();
create trigger grammar_lessons_archive before update on public.grammar_lessons
  for each row execute function private.archive_content();
create trigger listening_resources_archive before update on public.listening_resources
  for each row execute function private.archive_content();
create trigger reading_resources_archive before update on public.reading_resources
  for each row execute function private.archive_content();

-- Droits d'accès du contenu commun et des données personnelles.
-- Un test (tests/database) vérifie que chaque table a RLS et isole les utilisateurs.

-- 1. Données personnelles : lecture par leur propriétaire uniquement.
--    Les écritures seront ouvertes module par module, avec leurs fonctions serveur.
do $$
declare t text;
begin
  foreach t in array array[
    'user_vocabulary', 'review_sessions', 'review_schedule', 'review_history',
    'grammar_attempts', 'exercise_attempts',
    'placement_tests', 'placement_test_answers', 'skill_assessments',
    'ai_conversations', 'ai_messages', 'ai_feedback', 'recurring_mistakes',
    'ai_learning_context', 'ai_usage',
    'learning_goals', 'daily_activity', 'achievements',
    'offline_sync_queue', 'user_downloaded_content'
  ] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('grant all on public.%I to service_role', t);
    execute format(
      'create policy "lire ses donnees" on public.%I for select to authenticated
         using (user_id = (select auth.uid()))', t);
  end loop;
end $$;

grant select on public.user_statistics to authenticated, service_role;

-- Objectifs : choisis librement par l'utilisateur.
grant insert (user_id, kind, target), update (user_id, kind, target), delete on public.learning_goals to authenticated;
create policy "creer ses objectifs" on public.learning_goals for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy "modifier ses objectifs" on public.learning_goals for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy "supprimer ses objectifs" on public.learning_goals for delete to authenticated
  using (user_id = (select auth.uid()));

-- 2. Contenu avec statut : les membres lisent ce qui est publié, l'équipe gère tout.
do $$
declare t text;
begin
  foreach t in array array[
    'grammar_lessons', 'grammar_exercises', 'irregular_verbs',
    'listening_resources', 'reading_resources', 'exercises', 'placement_test_questions'
  ] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('grant insert, update, delete on public.%I to authenticated', t);
    execute format('grant all on public.%I to service_role', t);
    execute format(
      'create policy "lire le contenu publie" on public.%I for select to authenticated
         using (status = ''published'' or (select private.can_edit_content()))', t);
    execute format(
      'create policy "gerer le contenu" on public.%I for all to authenticated
         using ((select private.can_edit_content()))
         with check ((select private.can_edit_content()))', t);
    if t <> 'placement_test_questions' then
      execute format('grant select on public.%I to authenticated', t);
    end if;
  end loop;
end $$;

-- Les réponses attendues du test ne sont pas lisibles depuis l'API.
grant select (id, skill, cefr_level, type, prompt, status, created_at)
  on public.placement_test_questions to authenticated;

-- 3. Référentiels sans statut.
do $$
declare t text;
begin
  foreach t in array array['vocabulary_sources', 'vocabulary_categories'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format('grant all on public.%I to service_role', t);
    execute format('create policy "lire" on public.%I for select to authenticated using (true)', t);
    execute format(
      'create policy "gerer" on public.%I for all to authenticated
         using ((select private.can_edit_content()))
         with check ((select private.can_edit_content()))', t);
  end loop;
end $$;

-- 4. Mots : publiés, ou personnels pour leur propriétaire.
--    L'équipe gère le catalogue mais ne voit pas les mots personnels.
alter table public.vocabulary_words enable row level security;
grant select, insert, update, delete on public.vocabulary_words to authenticated;
grant all on public.vocabulary_words to service_role;
create policy "lire les mots" on public.vocabulary_words for select to authenticated using (
  owner_id = (select auth.uid())
  or (owner_id is null and (status = 'published' or (select private.can_edit_content())))
);
create policy "gerer le catalogue" on public.vocabulary_words for all to authenticated
  using (owner_id is null and (select private.can_edit_content()))
  with check (owner_id is null and (select private.can_edit_content()));

-- Les éléments d'une fiche suivent la visibilité de leur mot, filtrée par RLS.
do $$
declare t text;
begin
  foreach t in array array[
    'vocabulary_word_categories', 'vocabulary_pronunciations',
    'vocabulary_frequencies', 'vocabulary_senses'
  ] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format('grant all on public.%I to service_role', t);
    execute format(
      'create policy "lire avec le mot" on public.%I for select to authenticated
         using (exists (select 1 from public.vocabulary_words w where w.id = word_id))', t);
    execute format(
      'create policy "gerer le catalogue" on public.%1$I for all to authenticated
         using ((select private.can_edit_content()) and exists (
           select 1 from public.vocabulary_words w where w.id = word_id and w.owner_id is null))
         with check ((select private.can_edit_content()) and exists (
           select 1 from public.vocabulary_words w where w.id = word_id and w.owner_id is null))', t);
  end loop;
  foreach t in array array['vocabulary_examples', 'word_associations'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format('grant all on public.%I to service_role', t);
    execute format(
      'create policy "lire avec le sens" on public.%I for select to authenticated
         using (exists (select 1 from public.vocabulary_senses s where s.id = sense_id))', t);
    execute format(
      'create policy "gerer le catalogue" on public.%I for all to authenticated
         using ((select private.can_edit_content()) and exists (
           select 1 from public.vocabulary_senses s join public.vocabulary_words w on w.id = s.word_id
           where s.id = sense_id and w.owner_id is null))
         with check ((select private.can_edit_content()) and exists (
           select 1 from public.vocabulary_senses s join public.vocabulary_words w on w.id = s.word_id
           where s.id = sense_id and w.owner_id is null))', t);
  end loop;
end $$;

-- 5. Historique des versions : équipe uniquement, en lecture seule.
alter table public.content_revisions enable row level security;
grant select on public.content_revisions to authenticated;
grant all on public.content_revisions to service_role;
create policy "consulter les versions" on public.content_revisions for select to authenticated
  using ((select private.can_edit_content()));

-- Module Vocabulaire : import du contenu, catalogue consultable, mots suivis et mots personnels.

-- 1. Fiches --------------------------------------------------------------------

-- D'où vient le niveau affiché.
alter table public.vocabulary_words
  add column cefr_source_id uuid references public.vocabulary_sources (id);

-- Un mot personnel peut se limiter à une traduction. Le catalogue, lui, reste complet :
-- la fonction ci-dessous l'exige avant toute publication.
alter table public.vocabulary_senses
  alter column definition_en drop not null,
  alter column explanation_fr drop not null,
  alter column usage_fr drop not null;

create or replace function private.word_missing_fields(target uuid) returns text[]
language sql stable set search_path = '' as $$
  select array_remove(array[
    case when w.cefr_level is null then 'niveau' end,
    case when w.learning_rank is null then 'rang' end,
    -- Aucune source libre ne mesure la fréquence des expressions et des phrasal verbs :
    -- leur fiche dit que la fréquence est inconnue, plutôt que d'en inventer une.
    case when w.kind = 'word' and not exists (
      select 1 from public.vocabulary_frequencies f where f.word_id = w.id
    ) then 'fréquence sourcée' end,
    case when not exists (
      select 1 from public.vocabulary_pronunciations p where p.word_id = w.id
    ) then 'prononciation' end,
    case when not exists (
      select 1 from public.vocabulary_senses s where s.word_id = w.id
    ) then 'sens' end,
    case when exists (
      select 1 from public.vocabulary_senses s where s.word_id = w.id
        and (s.definition_en is null or s.explanation_fr is null or s.usage_fr is null)
    ) then 'explications' end,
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

-- 2. Import ----------------------------------------------------------------------

/* Appelée par supabase/seed.sql, jamais par l'application. Peut être relancée : une fiche
   existante est mise à jour en gardant son identifiant, donc la progression des utilisateurs.
   Un mot retiré des fichiers n'est pas effacé. */
create function private.import_vocabulary(sources jsonb, categories jsonb, words jsonb) returns void
language plpgsql set search_path = '' as $$
declare
  source_ids jsonb;
  word jsonb;
  sense jsonb;
  target uuid;
  new_sense uuid;
  sense_position bigint;
begin
  insert into public.vocabulary_sources (name, version, url, license, description)
  select s.name, s.version, s.url, s.license, s.description
  from jsonb_to_recordset(sources) as s(name text, version text, url text, license text, description text)
  on conflict (name, version) do update
    set url = excluded.url, license = excluded.license, description = excluded.description;

  select jsonb_object_agg(s.key, v.id) into source_ids
  from jsonb_to_recordset(sources) as s(key text, name text, version text)
  join public.vocabulary_sources v using (name, version);

  insert into public.vocabulary_categories (slug, label_fr, position)
  select c.slug, c.label_fr, c.position
  from jsonb_to_recordset(categories) as c(slug text, label_fr text, position smallint)
  on conflict (slug) do update set label_fr = excluded.label_fr, position = excluded.position;

  for word in select * from jsonb_array_elements(words) loop
    select id into target from public.vocabulary_words
    where lower(lemma) = lower(word ->> 'lemma')
      and word_class = (word ->> 'class')::public.word_class
      and owner_id is null;

    if target is null then
      insert into public.vocabulary_words (lemma, word_class)
      values (word ->> 'lemma', (word ->> 'class')::public.word_class) returning id into target;
    end if;

    delete from public.vocabulary_word_categories where word_id = target;
    insert into public.vocabulary_word_categories (word_id, category_id)
    select target, c.id from public.vocabulary_categories c
    where c.slug in (select jsonb_array_elements_text(word -> 'categories'));

    delete from public.vocabulary_pronunciations where word_id = target;
    insert into public.vocabulary_pronunciations (word_id, accent, ipa, spelling, source_id)
    select target, p.accent, p.ipa, p.spelling, (source_ids ->> p.source)::uuid
    from jsonb_to_recordset(word -> 'pronunciations')
      as p(accent public.english_accent, ipa text, spelling text, source text);

    delete from public.vocabulary_frequencies where word_id = target;
    insert into public.vocabulary_frequencies (word_id, source_id, rank, per_million)
    select target, (source_ids ->> f.source)::uuid, f.rank, f.per_million
    from jsonb_to_recordset(word -> 'frequencies') as f(source text, rank integer, per_million numeric);

    delete from public.vocabulary_senses where word_id = target;
    for sense, sense_position in
      select * from jsonb_array_elements(word -> 'senses') with ordinality
    loop
      insert into public.vocabulary_senses (
        word_id, position, translation_fr, alternative_translations, definition_en,
        explanation_fr, usage_fr, grammar_fr, common_mistakes_fr, regions, source_id
      ) values (
        target, sense_position, sense ->> 'translation',
        array(select jsonb_array_elements_text(sense -> 'alternatives')),
        sense ->> 'definition', sense ->> 'explanation', sense ->> 'usage',
        sense ->> 'grammar', sense ->> 'mistakes',
        array(select jsonb_array_elements_text(sense -> 'regions'))::public.english_accent[],
        (source_ids ->> 'redaction')::uuid
      ) returning id into new_sense;

      insert into public.vocabulary_examples (sense_id, position, text_en, text_fr, source_id)
      select new_sense, e.position, e.item ->> 'en', e.item ->> 'fr', (source_ids ->> 'redaction')::uuid
      from jsonb_array_elements(sense -> 'examples') with ordinality as e(item, position);

      insert into public.word_associations (sense_id, kind, text_en, text_fr)
      select new_sense, a.kind, a.en, a.fr
      from jsonb_to_recordset(sense -> 'associations') as a(kind text, en text, fr text);
    end loop;

    update public.vocabulary_words set
      lemma = word ->> 'lemma',
      kind = (word ->> 'kind')::public.word_kind,
      cefr_level = (word ->> 'level')::public.cefr_level,
      cefr_source_id = (source_ids ->> (word ->> 'level_source'))::uuid,
      register = (word ->> 'register')::public.word_register,
      learning_rank = (word ->> 'learning_rank')::integer,
      status = 'published'
    where id = target;
  end loop;
end $$;

-- 3. Catalogue -------------------------------------------------------------------

/* Recherche sans tenir compte des majuscules ni des accents. Même règle que
   normalizeSearch dans src/modules/vocabulary/domain.ts. */
create function private.normalize_search(value text) returns text
language sql immutable parallel safe set search_path = '' as $$
  select translate(replace(lower(value), 'œ', 'oe'), 'àâäçéèêëîïôöùûüÿ’', 'aaaceeeeiioouuuy''')
$$;
grant execute on function private.normalize_search(text) to authenticated;

-- Une ligne par mot visible, avec l'état d'apprentissage de l'utilisateur connecté.
create view public.vocabulary_catalog with (security_invoker = true) as
select
  w.id,
  w.lemma,
  w.word_class,
  w.kind,
  w.cefr_level,
  w.learning_rank,
  w.owner_id is not null as is_personal,
  s.translation_fr,
  case
    when f.per_million >= 1000 then 'very_common'
    when f.per_million >= 100 then 'common'
    when f.per_million is not null then 'less_common'
  end as frequency_band,
  array(
    select c.slug from public.vocabulary_word_categories wc
    join public.vocabulary_categories c on c.id = wc.category_id
    where wc.word_id = w.id
  ) as categories,
  v.status as learning_status,
  private.normalize_search(
    concat_ws(' ', w.lemma, s.translation_fr, array_to_string(s.alternative_translations, ' '))
  ) as search_text
from public.vocabulary_words w
left join public.vocabulary_senses s on s.word_id = w.id and s.position = 1
left join lateral (
  select fr.per_million from public.vocabulary_frequencies fr
  join public.vocabulary_sources so on so.id = fr.source_id
  where fr.word_id = w.id and so.name = 'wordfreq' limit 1
) f on true
left join public.user_vocabulary v on v.word_id = w.id and v.user_id = (select auth.uid())
where w.owner_id is not null or w.status = 'published';
grant select on public.vocabulary_catalog to authenticated, service_role;

-- 4. Mots suivis -------------------------------------------------------------------

-- Le compteur du jour est recalculé, jamais incrémenté : ajouter puis retirer un mot
-- plusieurs fois ne le gonfle pas.
create function private.refresh_new_words(target uuid) returns void
language sql set search_path = '' as $$
  insert into public.daily_activity (user_id, day, new_words)
  select p.id, (now() at time zone p.timezone)::date, count(v.id)
  from public.profiles p
  left join public.user_vocabulary v on v.user_id = p.id
    and (v.started_at at time zone p.timezone)::date = (now() at time zone p.timezone)::date
  where p.id = target
  group by p.id
  on conflict (user_id, day) do update set new_words = excluded.new_words
$$;

create function public.start_word(target uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := (select auth.uid());
begin
  if not exists (
    select 1 from public.vocabulary_words w
    where w.id = target and (w.owner_id = me or (w.owner_id is null and w.status = 'published'))
  ) then
    raise exception 'Mot introuvable' using errcode = 'P0002';
  end if;
  insert into public.user_vocabulary (user_id, word_id, origin)
  select me, w.id, case when w.owner_id is null then 'catalog' else 'personal' end
  from public.vocabulary_words w where w.id = target
  on conflict (user_id, word_id) do update set status = 'learning'
    where public.user_vocabulary.status = 'suspended';
  perform private.refresh_new_words(me);
end $$;

-- Un mot déjà révisé est mis de côté, pour garder son historique.
create function public.stop_word(target uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := (select auth.uid());
begin
  update public.user_vocabulary v set status = 'suspended'
  where v.user_id = me and v.word_id = target
    and exists (select 1 from public.review_history h where h.user_vocabulary_id = v.id);
  if not found then
    delete from public.user_vocabulary v where v.user_id = me and v.word_id = target;
  end if;
  perform private.refresh_new_words(me);
end $$;

-- 5. Mots personnels -----------------------------------------------------------------

create function public.save_personal_word(
  lemma text,
  word_class public.word_class,
  translation text,
  alternatives text[] default '{}',
  definition text default null,
  note text default null,
  example_en text default null,
  example_fr text default null,
  target uuid default null
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := (select auth.uid());
  sense uuid;
begin
  -- Les fonctions sont appelables directement : les limites du formulaire sont revérifiées ici.
  if me is null
    or char_length(trim(coalesce(save_personal_word.lemma, ''))) not between 1 and 80
    or char_length(trim(coalesce(translation, ''))) not between 1 and 120
    or coalesce(cardinality(alternatives), 0) > 10
    or char_length(array_to_string(alternatives, '')) > 600
    or char_length(definition) > 500
    or char_length(note) > 500
    or char_length(example_en) > 300
    or char_length(example_fr) > 300
    or (example_en is null) <> (example_fr is null)
  then
    raise exception 'Mot personnel invalide' using errcode = '22023';
  end if;

  if target is null then
    if (select count(*) from public.vocabulary_words w where w.owner_id = me) >= 5000 then
      raise exception 'Limite de mots personnels atteinte' using errcode = '54000';
    end if;
    insert into public.vocabulary_words (owner_id, lemma, word_class)
    values (me, trim(save_personal_word.lemma), save_personal_word.word_class)
    returning id into target;
  else
    update public.vocabulary_words w
    set lemma = trim(save_personal_word.lemma), word_class = save_personal_word.word_class
    where w.id = target and w.owner_id = me;
    if not found then
      raise exception 'Mot introuvable' using errcode = 'P0002';
    end if;
    delete from public.vocabulary_senses s where s.word_id = target;
  end if;

  insert into public.vocabulary_senses
    (word_id, translation_fr, alternative_translations, definition_en, explanation_fr)
  values (target, trim(translation), coalesce(alternatives, '{}'), definition, save_personal_word.note)
  returning id into sense;
  if example_en is not null then
    insert into public.vocabulary_examples (sense_id, text_en, text_fr)
    values (sense, example_en, example_fr);
  end if;

  perform public.start_word(target);
  return target;
end $$;

create function public.delete_personal_word(target uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.vocabulary_words w where w.id = target and w.owner_id = (select auth.uid());
  if not found then
    raise exception 'Mot introuvable' using errcode = 'P0002';
  end if;
  perform private.refresh_new_words((select auth.uid()));
end $$;

grant execute on function
  public.start_word(uuid),
  public.stop_word(uuid),
  public.save_personal_word(text, public.word_class, text, text[], text, text, text, text, uuid),
  public.delete_personal_word(uuid)
to authenticated;

-- Test de niveau adaptatif : vocabulaire, grammaire et compréhension écrite.
-- Tout se passe dans la base : le navigateur ne reçoit jamais la bonne réponse et ne peut
-- ni choisir sa question, ni écrire son niveau.

-- Appelée par supabase/seed.sql. Une question retirée est archivée, pas effacée :
-- des réponses enregistrées peuvent encore y faire référence.
create function private.import_placement_questions(questions jsonb) returns void
language plpgsql set search_path = '' as $$
begin
  insert into public.placement_test_questions (id, skill, cefr_level, type, prompt, answer_key, status)
  select q.id, q.skill, q.level, 'choice', q.prompt, jsonb_build_object('correct', q.correct), 'published'
  from jsonb_to_recordset(questions)
    as q(id uuid, skill public.skill, level public.cefr_level, prompt jsonb, correct integer)
  on conflict (id) do update set
    skill = excluded.skill, cefr_level = excluded.cefr_level, prompt = excluded.prompt,
    answer_key = excluded.answer_key, status = 'published';
  update public.placement_test_questions set status = 'archived'
  where type = 'choice' and id not in (select (q ->> 'id')::uuid from jsonb_array_elements(questions) q);
end $$;

-- Déroulé du test : compétences dans l'ordre, avec leur nombre de questions.
create function private.placement_plan() returns table (step integer, skill public.skill, planned integer)
language sql immutable set search_path = '' as $$
  values (1, 'vocabulary'::public.skill, 7), (2, 'grammar', 7), (3, 'reading', 5)
$$;

/* Niveau le plus probable au vu des réponses, de A1 à C1.
   Pour chaque niveau supposé, on calcule la probabilité d'obtenir ces réponses : une personne
   réussit environ 77 % des questions de son niveau, 38 % au niveau suivant, 96 % au niveau
   précédent, avec 15 % de réussite au hasard. La confiance est la probabilité du niveau retenu. */
create function private.placement_estimate(test uuid, target public.skill)
returns table (level public.cefr_level, confidence numeric)
language sql stable set search_path = '' as $$
  with candidates as (
    select l.level, l.ability from (values
      ('A1'::public.cefr_level, 1), ('A2', 2), ('B1', 3), ('B2', 4), ('C1', 5)
    ) as l(level, ability)
  ),
  likelihood as (
    select c.level, c.ability, exp(coalesce(sum(ln(
      case when a.score = 1 then p.success else 1 - p.success end
    )), 0)) as weight
    from candidates c
    left join (
      public.placement_test_answers a
      join public.placement_test_questions q on q.id = a.question_id and q.skill = target
      join candidates d on d.level = q.cefr_level
    ) on a.test_id = test
    left join lateral (
      select 0.15 + 0.85 / (1 + exp(-2.0 * (c.ability - d.ability + 0.5))) as success
    ) p on true
    group by c.level, c.ability
  )
  select l.level, round((l.weight / sum(l.weight) over ())::numeric, 3)
  from likelihood l order by l.weight desc, l.ability limit 1
$$;

/* Prochaine question : au niveau estimé jusque-là ou juste au-dessus, jamais posée dans ce test. La difficulté
   change d'un seul niveau à la fois, pour ne pas passer de A1 à C1 après une réussite. Le choix est
   stable, donc recharger la page redonne la même question. */
create function private.placement_next(test uuid)
returns table (question_id uuid, answered integer, total integer)
language plpgsql stable set search_path = '' as $$
declare
  part record;
  done integer;
  previous public.skill;
  levels constant public.cefr_level[] := enum_range(null::public.cefr_level);
  aim integer;
  last_level integer;
begin
  select count(*) into answered from public.placement_test_answers a where a.test_id = test;
  select sum(planned) into total from private.placement_plan();
  for part in select * from private.placement_plan() order by step loop
    select count(*) into done from public.placement_test_answers a
    join public.placement_test_questions q on q.id = a.question_id
    where a.test_id = test and q.skill = part.skill;
    if done < part.planned then
      -- Une compétence commence au niveau trouvé pour la précédente ; le test commence en A2.
      if done > 0 then
        select array_position(levels, q.cefr_level) into last_level
        from public.placement_test_answers a
        join public.placement_test_questions q on q.id = a.question_id
        where a.test_id = test and q.skill = part.skill
        order by a.answered_at desc limit 1;
        select array_position(levels, e.level) into aim from private.placement_estimate(test, part.skill) e;
        -- Un niveau se confirme des deux côtés : réussir le sien, et échouer au suivant.
        -- On pose donc autant de questions à l'un qu'à l'autre.
        select case
          when count(*) filter (where q.cefr_level = levels[aim])
             > count(*) filter (where q.cefr_level = levels[aim + 1]) then aim + 1
          else aim
        end into aim
        from public.placement_test_answers a
        join public.placement_test_questions q on q.id = a.question_id
        where a.test_id = test and q.skill = part.skill;
        aim := greatest(last_level - 1, least(last_level + 1, aim));
      elsif previous is not null then
        select array_position(levels, e.level) into aim from private.placement_estimate(test, previous) e;
      else
        aim := array_position(levels, 'A2');
      end if;
      select q.id into question_id from public.placement_test_questions q
      where q.skill = part.skill and q.status = 'published'
        and not exists (
          select 1 from public.placement_test_answers a where a.test_id = test and a.question_id = q.id
        )
      order by
        abs(array_position(levels, q.cefr_level) - aim),
        md5(test::text || q.id::text)
      limit 1;
      if question_id is not null then
        return next;
        return;
      end if;
    end if;
    previous := part.skill;
  end loop;
  return next; -- question_id nul : le test est terminé
end $$;

create function public.start_placement_test() returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.placement_test_questions where status = 'published') then
    raise exception 'Aucune question publiée' using errcode = 'P0002';
  end if;
  insert into public.placement_tests (user_id) values ((select auth.uid()))
  on conflict (user_id) where status = 'in_progress' do nothing;
end $$;

-- Question en cours, ou aucune ligne si aucun test n'est commencé.
create function public.current_placement_question()
returns table (id uuid, skill public.skill, prompt jsonb, answered integer, total integer)
language sql stable security definer set search_path = '' as $$
  select q.id, q.skill, q.prompt, n.answered, n.total
  from public.placement_tests t
  cross join lateral private.placement_next(t.id) n
  join public.placement_test_questions q on q.id = n.question_id
  where t.user_id = (select auth.uid()) and t.status = 'in_progress'
$$;

/* Enregistre une réponse (choice nul : « je ne sais pas ») et dit si le test est fini.
   Une réponse envoyée deux fois compte une fois. */
create function public.answer_placement_question(question uuid, choice integer) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := (select auth.uid());
  test uuid;
  expected uuid;
begin
  select t.id into test from public.placement_tests t
  where t.user_id = me and t.status = 'in_progress' for update;
  if test is null then
    return exists (
      select 1 from public.placement_test_answers a
      join public.placement_tests t on t.id = a.test_id and t.status = 'completed'
      where a.user_id = me and a.question_id = question
    );
  end if;

  select n.question_id into expected from private.placement_next(test) n;
  if question = expected then
    insert into public.placement_test_answers (user_id, test_id, question_id, answer, score, answered_at)
    select me, test, q.id, jsonb_build_object('choice', choice),
      case when choice = (q.answer_key ->> 'correct')::integer then 1 else 0 end, clock_timestamp()
    from public.placement_test_questions q where q.id = question;
  elsif not exists (
    select 1 from public.placement_test_answers a where a.test_id = test and a.question_id = question
  ) then
    raise exception 'Cette question n''est pas la question en cours' using errcode = '22023';
  end if;

  select n.question_id into expected from private.placement_next(test) n;
  if expected is not null then
    return false;
  end if;

  update public.placement_tests set status = 'completed', completed_at = now() where id = test;
  insert into public.skill_assessments
    (user_id, skill, cefr_level, confidence, origin, placement_test_id, evidence)
  select me, p.skill, e.level, e.confidence, 'placement', test, r.evidence
  from private.placement_plan() p
  cross join lateral private.placement_estimate(test, p.skill) e
  cross join lateral (
    select jsonb_build_object(
      'answered', count(*),
      'correct', count(*) filter (where a.score = 1),
      -- Thèmes manqués à la portée de l'utilisateur, les plus faciles d'abord.
      'missed_topics', coalesce((
        select jsonb_agg(m.topic order by m.level) from (
          select q2.prompt ->> 'topic' as topic, min(q2.cefr_level) as level
          from public.placement_test_answers a2
          join public.placement_test_questions q2 on q2.id = a2.question_id
          where a2.test_id = test and q2.skill = p.skill and a2.score = 0 and q2.cefr_level <= e.level
          group by 1
        ) m
      ), '[]'::jsonb)
    ) as evidence
    from public.placement_test_answers a
    join public.placement_test_questions q on q.id = a.question_id
    where a.test_id = test and q.skill = p.skill
  ) r;
  return true;
end $$;

grant execute on function
  public.start_placement_test(),
  public.current_placement_question(),
  public.answer_placement_question(uuid, integer)
to authenticated;

-- Révision espacée : calcul des échéances, choix des mots, enregistrement des réponses.

-- 1. Réglages -------------------------------------------------------------------------

-- Une seule ligne, modifiable sans toucher au code.
create table private.review_settings (
  id boolean primary key default true check (id),
  -- Écarts depuis l'apprentissage : jour 1, jour 3, jour 7, jour 21.
  initial_offsets smallint[] not null default '{0, 2, 6, 20}' check (cardinality(initial_offsets) = 4),
  -- Paramètres par défaut de FSRS-6 (https://github.com/open-spaced-repetition/py-fsrs).
  fsrs_weights double precision[] not null default '{
    0.212, 1.2931, 2.3065, 8.2956, 6.4133, 0.8334, 3.0194, 0.001, 1.8722, 0.1666, 0.796,
    1.4835, 0.0614, 0.2629, 1.6483, 0.6014, 1.8729, 0.5425, 0.0912, 0.0658, 0.1542
  }' check (cardinality(fsrs_weights) = 21),
  -- Un mot revient quand la probabilité de s'en souvenir descend à cette valeur.
  retention double precision not null default 0.9 check (retention between 0.7 and 0.99),
  max_interval_days integer not null default 365 check (max_interval_days between 30 and 3650),
  -- Hors parcours initial, un mot est acquis à partir de cet intervalle.
  acquired_interval_days smallint not null default 14,
  session_size smallint not null default 20 check (session_size between 5 and 100),
  new_words_per_session smallint not null default 10 check (new_words_per_session >= 0),
  default_daily_new_words smallint not null default 10 check (default_daily_new_words >= 0)
);
insert into private.review_settings default values;

-- Mots de la session, dans l'ordre. Les réponses déjà données sont dans review_history.
alter table public.review_sessions add column word_ids uuid[] not null default '{}';

-- 2. Algorithme -----------------------------------------------------------------------

-- Mémoire d'un mot après une réponse : formules de FSRS-6.
create function private.fsrs_memory(
  inout stability double precision,
  inout difficulty double precision,
  elapsed_days integer,
  rating public.review_rating,
  w double precision[]
) language plpgsql immutable set search_path = '' as $$
declare
  grade integer := array_position(enum_range(null::public.review_rating), rating);
  decay double precision := -w[21];
  factor double precision := power(0.9, 1 / decay) - 1;
  recall double precision;
  before double precision := difficulty;
begin
  if stability is null then
    stability := w[grade];
    difficulty := least(10, greatest(1, w[5] - exp(w[6] * (grade - 1)) + 1));
    return;
  end if;
  recall := power(1 + factor * greatest(elapsed_days, 0) / stability, decay);
  difficulty := before - w[7] * (grade - 3) * (10 - before) / 9;
  difficulty := least(10, greatest(1,
    w[8] * (w[5] - exp(w[6] * 3) + 1) + (1 - w[8]) * difficulty));
  if grade = 1 then
    stability := least(
      w[12] * power(before, -w[13]) * (power(stability + 1, w[14]) - 1) * exp((1 - recall) * w[15]),
      stability / exp(w[18] * w[19]));
  else
    stability := stability * (1 + exp(w[9]) * (11 - before) * power(stability, -w[10])
      * (exp((1 - recall) * w[11]) - 1)
      * case when grade = 2 then w[16] else 1 end
      * case when grade = 4 then w[17] else 1 end);
  end if;
  stability := greatest(stability, 0.001);
end $$;

create type private.review_outcome as (
  phase text, step smallint, stability double precision, difficulty double precision,
  interval_days integer, is_lapse boolean, acquired boolean
);

-- Prochain rendez-vous d'un mot. Un mot jamais vu a la phase « initial » et l'étape 0.
create function private.next_review(
  phase text, step smallint, stability double precision, difficulty double precision,
  elapsed_days integer, rating public.review_rating
) returns private.review_outcome
language plpgsql stable set search_path = '' as $$
declare
  s private.review_settings;
  result private.review_outcome;
  decay double precision;
  adaptive_days integer;
begin
  select * into s from private.review_settings;
  select m.stability, m.difficulty into result.stability, result.difficulty
  from private.fsrs_memory(stability, difficulty, elapsed_days, rating, s.fsrs_weights) m;
  decay := -s.fsrs_weights[21];
  adaptive_days := least(s.max_interval_days, greatest(1, round(
    result.stability / (power(0.9, 1 / decay) - 1) * (power(s.retention, 1 / decay) - 1))));
  result.is_lapse := rating = 'again' and (phase <> 'initial' or step > 0);

  if rating = 'again' then
    -- Oublié : retour le lendemain, et le parcours initial recommence s'il n'était pas fini.
    result.phase := case when phase = 'initial' then 'initial' else 'relearning' end;
    result.step := case when phase = 'initial' then 0 else step end;
    result.interval_days := 1;
  elsif phase = 'initial' and rating = 'hard' then
    -- Difficile : même étape, deux fois plus tôt.
    result.phase := 'initial';
    result.step := greatest(step, 1);
    result.interval_days := greatest(1,
      (s.initial_offsets[result.step + 1] - s.initial_offsets[result.step]) / 2);
  elsif phase = 'initial' and step < 3 then
    -- Réussi : étape suivante. Très facile : une étape est sautée, jamais celle du jour 21.
    result.phase := 'initial';
    result.step := least(3, step + case when rating = 'easy' then 2 else 1 end);
    result.interval_days := s.initial_offsets[result.step + 1] - s.initial_offsets[step + 1];
  else
    result.phase := case when phase = 'relearning' and rating = 'hard' then 'relearning' else 'adaptive' end;
    result.step := step;
    result.interval_days := case
      when phase = 'initial' then greatest(adaptive_days, s.initial_offsets[4] + 1)
      else adaptive_days
    end;
  end if;
  result.acquired := result.phase = 'adaptive' and result.interval_days >= s.acquired_interval_days;
  return result;
end $$;

-- Jours entiers écoulés, dans le fuseau de l'utilisateur.
create function private.local_days_since(moment timestamptz, zone text) returns integer
language sql stable set search_path = '' as $$
  select (now() at time zone zone)::date - (moment at time zone zone)::date
$$;

-- 3. Choix des mots ---------------------------------------------------------------------

create function private.vocabulary_level(target uuid) returns integer
language sql stable set search_path = '' as $$
  select coalesce((
    select array_position(enum_range(a.cefr_level), a.cefr_level) from public.skill_assessments a
    where a.user_id = target and a.skill = 'vocabulary'
    order by a.assessed_at desc limit 1
  ), 1)
$$;

create function private.due_review_words(target uuid) returns table (user_vocabulary_id uuid, priority double precision)
language sql stable set search_path = '' as $$
  select r.user_vocabulary_id,
    -- Cinq critères entre 0 et 1, du plus au moins important.
    5 * least(1, extract(epoch from now() - r.due_at)
      / greatest(86400, extract(epoch from r.due_at - r.last_reviewed_at)))
    + 4 * coalesce(r.difficulty, 5) / 10
    + 3 * coalesce(1 / (1 + w.learning_rank / 1000.0), 0.5)
    + 2 * case when array_position(enum_range(w.cefr_level), w.cefr_level) > private.vocabulary_level(target)
        then 0 else 1 end
    + 1 / (1 + coalesce(r.stability, 0) / 10)
  from public.review_schedule r
  join public.user_vocabulary v on v.id = r.user_vocabulary_id
  join public.vocabulary_words w on w.id = v.word_id
  where r.user_id = target and r.due_at <= now() and v.status <> 'suspended'
    and (w.owner_id = target or w.status = 'published')
$$;

-- Nouveaux mots à proposer : d'abord ceux que l'utilisateur a choisis, puis ceux de son
-- niveau dans la limite de son objectif du jour. user_vocabulary_id est nul pour ces derniers.
create function private.new_review_words(target uuid, room integer)
returns table (word_id uuid, user_vocabulary_id uuid)
language plpgsql stable set search_path = '' as $$
declare
  s private.review_settings;
  chosen integer;
  daily integer;
  level integer := private.vocabulary_level(target);
begin
  select * into s from private.review_settings;
  room := greatest(0, least(room, s.new_words_per_session));
  return query
    select v.word_id, v.id from public.user_vocabulary v
    join public.vocabulary_words w on w.id = v.word_id
    where v.user_id = target and v.status <> 'suspended'
      and (w.owner_id = target or w.status = 'published')
      and not exists (select 1 from public.review_schedule r where r.user_vocabulary_id = v.id)
    order by v.started_at, w.learning_rank nulls last limit room;
  get diagnostics chosen = row_count;

  select coalesce(
      (select g.target from public.learning_goals g where g.user_id = p.id and g.kind = 'new_words'),
      s.default_daily_new_words)
    - (select count(*) from public.user_vocabulary v
       where v.user_id = p.id and private.local_days_since(v.started_at, p.timezone) = 0)
  into daily from public.profiles p where p.id = target;

  return query
    select w.id, null::uuid
    from public.vocabulary_words w
    cross join lateral (
      select array_position(enum_range(w.cefr_level), w.cefr_level) - level as gap
    ) g
    where w.owner_id is null and w.status = 'published'
      and not exists (select 1 from public.user_vocabulary v where v.user_id = target and v.word_id = w.id)
    order by case when g.gap >= 0 then g.gap else 10 - g.gap end, w.learning_rank nulls last, w.id
    limit greatest(0, least(room - chosen, daily));
end $$;

-- 4. Sessions ---------------------------------------------------------------------------

-- Mots de la session encore sans réponse.
create function private.remaining_review_words(target uuid)
returns table (user_vocabulary_id uuid, "position" bigint)
language sql stable set search_path = '' as $$
  select v.id, item.ordinality
  from public.review_sessions s
  cross join lateral unnest(s.word_ids) with ordinality as item (id, ordinality)
  join public.user_vocabulary v on v.id = item.id and v.user_id = s.user_id and v.status <> 'suspended'
  where s.id = target and not exists (
    select 1 from public.review_history h where h.session_id = s.id and h.user_vocabulary_id = v.id
  )
$$;

-- Termine une session. Seule une session menée au bout compte dans l'activité du jour.
create function private.close_review_session(target uuid, is_complete boolean) returns void
language plpgsql set search_path = '' as $$
declare
  owner uuid;
begin
  delete from public.review_sessions s
  where s.id = target and not exists (select 1 from public.review_history h where h.session_id = s.id);
  update public.review_sessions s set completed_at = now(), duration_seconds = (
    select round(coalesce(sum(h.response_ms), 0) / 1000.0) from public.review_history h where h.session_id = s.id
  )
  where s.id = target and s.completed_at is null returning s.user_id into owner;
  if owner is not null and is_complete then
    insert into public.daily_activity (user_id, day, sessions, review_sessions)
    select p.id, (now() at time zone p.timezone)::date, 1, 1 from public.profiles p where p.id = owner
    on conflict (user_id, day) do update set
      sessions = public.daily_activity.sessions + 1,
      review_sessions = public.daily_activity.review_sessions + 1;
  end if;
end $$;

-- Session en cours, reprise pendant 24 heures.
create function private.open_review_session(target uuid) returns uuid
language sql stable set search_path = '' as $$
  select s.id from public.review_sessions s
  where s.user_id = target and s.completed_at is null and s.started_at > now() - interval '24 hours'
    and exists (select 1 from private.remaining_review_words(s.id))
  order by s.started_at desc limit 1
$$;

create function public.review_overview() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'open_remaining', (select count(*) from private.remaining_review_words(private.open_review_session(me.id))),
    'due', due.total,
    'new', (select count(*) from private.new_review_words(me.id, s.session_size - due.total)),
    'session_size', s.session_size,
    -- Révisions prévues sur sept jours, retard compris dans le premier.
    'upcoming', (
      select jsonb_agg(jsonb_build_object('day', d.day::date, 'count', (
        select count(*) from public.review_schedule r
        join public.user_vocabulary v on v.id = r.user_vocabulary_id and v.status <> 'suspended'
        where r.user_id = me.id and case
          when d.day::date = me.today then (r.due_at at time zone me.timezone)::date <= me.today
          else (r.due_at at time zone me.timezone)::date = d.day::date end
      )) order by d.day)
      from generate_series(me.today, me.today + 6, interval '1 day') as d (day)
    )
  )
  from private.review_settings s,
    (select p.id, p.timezone, (now() at time zone p.timezone)::date as today
     from public.profiles p where p.id = (select auth.uid())) me,
    lateral (select count(*)::integer as total from private.due_review_words(me.id)) due
$$;

-- Reprend la session ouverte ou en prépare une. Renvoie null s'il n'y a rien à réviser.
create function public.start_review_session() returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := (select auth.uid());
  size integer := (select s.session_size from private.review_settings s);
  session uuid;
  stale record;
  due uuid[];
  fresh uuid[];
  picked uuid[];
begin
  -- Un double appui ne prépare qu'une session.
  perform 1 from public.profiles p where p.id = me for update;
  if not found then
    raise exception 'Compte introuvable' using errcode = 'P0002';
  end if;
  session := private.open_review_session(me);
  if session is not null then
    return session;
  end if;
  for stale in select s.id from public.review_sessions s where s.user_id = me and s.completed_at is null loop
    perform private.close_review_session(stale.id,
      not exists (select 1 from private.remaining_review_words(stale.id)));
  end loop;

  due := array(
    select d.user_vocabulary_id from private.due_review_words(me) d order by d.priority desc limit size);
  with candidates as (
    select * from private.new_review_words(me, size - cardinality(due))
  ), added as (
    insert into public.user_vocabulary (user_id, word_id, origin)
    select me, c.word_id, 'catalog' from candidates c where c.user_vocabulary_id is null
    returning id
  )
  select array(
    select c.user_vocabulary_id from candidates c where c.user_vocabulary_id is not null
    union all select a.id from added a
  ) into fresh;
  perform private.refresh_new_words(me);

  -- Chaque nature de mot est répartie sur toute la session, les plus urgents d'abord.
  select array_agg(mixed.id order by mixed.place, mixed.urgency) into picked from (
    select item.id, item.urgency,
      (row_number() over (partition by item.id = any (fresh), w.word_class order by item.urgency) - 0.5)
        / count(*) over (partition by item.id = any (fresh), w.word_class) as place
    from unnest(due || fresh) with ordinality as item (id, urgency)
    join public.user_vocabulary v on v.id = item.id
    join public.vocabulary_words w on w.id = v.word_id
  ) mixed;
  if picked is null then
    return null;
  end if;
  insert into public.review_sessions (user_id, planned_count, word_ids)
  values (me, cardinality(picked), picked) returning id into session;
  return session;
end $$;

-- Contenu de la session en cours : tout est envoyé d'un coup, pour enchaîner sans attente.
create function public.current_review_session() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', s.id,
    'total', s.planned_count,
    'items', (
      select jsonb_agg(jsonb_build_object(
        'id', v.id,
        'word_id', w.id,
        'lemma', w.lemma,
        'kind', w.kind,
        'word_class', w.word_class,
        'phase', coalesce(r.phase, 'initial'),
        'step', coalesce(r.initial_step, 0),
        'repetitions', coalesce(r.repetitions, 0),
        'translation', sense.translation_fr,
        'alternatives', sense.alternative_translations,
        'definition', sense.definition_en,
        'explanation', sense.explanation_fr,
        'examples', (
          select coalesce(jsonb_agg(jsonb_build_object('en', e.text_en, 'fr', e.text_fr) order by e.position), '[]')
          from public.vocabulary_examples e where e.sense_id = sense.id),
        'pronunciations', (
          select coalesce(jsonb_agg(jsonb_build_object('accent', p.accent, 'ipa', p.ipa, 'spelling', p.spelling)), '[]')
          from public.vocabulary_pronunciations p where p.word_id = w.id),
        -- Mauvaises réponses : de vrais mots de même nature, sans traduction commune.
        'others', (
          select coalesce(jsonb_agg(jsonb_build_object('lemma', o.lemma, 'translation', o.translation_fr)), '[]')
          from (
            select ow.lemma, os.translation_fr
            from public.vocabulary_words ow
            join public.vocabulary_senses os on os.word_id = ow.id and os.position = 1
            where ow.owner_id is null and ow.status = 'published' and lower(ow.lemma) <> lower(w.lemma)
              and not exists (
                select 1 from public.vocabulary_senses a, public.vocabulary_senses b
                where a.word_id = w.id and b.word_id = ow.id
                  and (a.translation_fr || a.alternative_translations)
                    && (b.translation_fr || b.alternative_translations))
            order by (ow.word_class = w.word_class) desc, (ow.cefr_level = w.cefr_level) desc nulls last,
              md5(ow.id::text || s.id::text)
            limit 3
          ) o),
        'intervals', (
          select jsonb_object_agg(g.rating, (private.next_review(
            coalesce(r.phase, 'initial'), coalesce(r.initial_step, 0::smallint), r.stability, r.difficulty,
            private.local_days_since(r.last_reviewed_at, profile.timezone), g.rating)).interval_days)
          from unnest(enum_range(null::public.review_rating)) as g (rating))
      ) order by item.position)
      from private.remaining_review_words(s.id) item
      join public.user_vocabulary v on v.id = item.user_vocabulary_id
      join public.vocabulary_words w on w.id = v.word_id
      join public.vocabulary_senses sense on sense.word_id = w.id and sense.position = 1
      left join public.review_schedule r on r.user_vocabulary_id = v.id
    )
  )
  from public.review_sessions s
  join public.profiles profile on profile.id = s.user_id
  where s.id = private.open_review_session((select auth.uid()))
$$;

-- 5. Réponses -----------------------------------------------------------------------------

-- Enregistre une réponse et fixe la prochaine date. Renvoie vrai si la session est terminée.
-- Une réponse envoyée deux fois, par exemple après une coupure, ne compte qu'une fois.
create function public.submit_review(
  session uuid,
  word uuid,
  rating public.review_rating,
  exercise text,
  correct boolean,
  response_ms integer,
  operation uuid
) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := (select auth.uid());
  zone text;
  before public.review_schedule;
  outcome private.review_outcome;
  next_due timestamptz;
  spent integer := least(greatest(coalesce(submit_review.response_ms, 0), 0), 120000);
begin
  select p.timezone into zone from public.profiles p where p.id = me for update;
  if operation is null or submit_review.rating is null or exercise is null or exercise not in (
      'choose_translation', 'choose_word', 'listen', 'definition', 'type_word', 'gap', 'own_sentence', 'explain')
    -- Une mauvaise réponse ne peut pas être notée comme connue.
    or (correct is false and submit_review.rating in ('good', 'easy'))
    or not exists (select 1 from public.review_sessions s
      where s.id = session and s.user_id = me and word = any (s.word_ids))
  then
    raise exception 'Réponse invalide' using errcode = '22023';
  end if;
  if exists (select 1 from public.review_history h where h.user_id = me
    and (h.client_operation_id = operation or (h.session_id = session and h.user_vocabulary_id = word)))
  then
    return not exists (select 1 from private.remaining_review_words(session));
  end if;
  if not exists (select 1 from private.remaining_review_words(session) r where r.user_vocabulary_id = word)
    or exists (select 1 from public.review_sessions s where s.id = session and s.completed_at is not null)
  then
    raise exception 'Mot ou session indisponible' using errcode = 'P0002';
  end if;

  select * into before from public.review_schedule r where r.user_vocabulary_id = word;
  outcome := private.next_review(
    coalesce(before.phase, 'initial'), coalesce(before.initial_step, 0::smallint),
    before.stability, before.difficulty,
    private.local_days_since(before.last_reviewed_at, zone), submit_review.rating);
  -- Le mot est disponible dès le début de la journée prévue.
  next_due := ((now() at time zone zone)::date + outcome.interval_days)::timestamp at time zone zone;

  insert into public.review_schedule as r (
    user_vocabulary_id, user_id, phase, initial_step, stability, difficulty,
    repetitions, lapses, due_at, last_reviewed_at, algorithm)
  values (word, me, outcome.phase, outcome.step, outcome.stability, outcome.difficulty,
    1, outcome.is_lapse::integer, next_due, now(), 'oz-1/fsrs-6')
  on conflict (user_vocabulary_id) do update set
    phase = excluded.phase, initial_step = excluded.initial_step, stability = excluded.stability,
    difficulty = excluded.difficulty, repetitions = r.repetitions + 1, lapses = r.lapses + excluded.lapses,
    due_at = excluded.due_at, last_reviewed_at = excluded.last_reviewed_at, algorithm = excluded.algorithm;

  update public.user_vocabulary v set
    status = case when outcome.acquired then 'acquired' else 'learning' end,
    acquired_at = case when outcome.acquired then coalesce(v.acquired_at, now()) end
  where v.id = word;

  insert into public.review_history (
    user_id, user_vocabulary_id, session_id, client_operation_id, rating, exercise_type,
    answered_correctly, response_ms, due_before, due_after, stability_after, difficulty_after, reviewed_at)
  values (me, word, session, operation, submit_review.rating, exercise,
    correct, spent, before.due_at, next_due, outcome.stability, outcome.difficulty, now());

  insert into public.daily_activity (user_id, day, reviews, study_seconds)
  values (me, (now() at time zone zone)::date, 1, round(spent / 1000.0))
  on conflict (user_id, day) do update set
    reviews = public.daily_activity.reviews + 1,
    study_seconds = public.daily_activity.study_seconds + excluded.study_seconds;

  if exists (select 1 from private.remaining_review_words(session)) then
    return false;
  end if;
  perform private.close_review_session(session, true);
  return true;
end $$;

grant execute on function
  public.review_overview(),
  public.start_review_session(),
  public.current_review_session(),
  public.submit_review(uuid, uuid, public.review_rating, text, boolean, integer, uuid)
to authenticated;

-- Grammaire : import des leçons, exercices corrigés par la base, suivi des résultats.

-- La bonne réponse et son explication n'arrivent qu'après la réponse de l'utilisateur.
revoke select on public.grammar_exercises from authenticated;
grant select (id, lesson_id, type, difficulty, position, prompt, status) on public.grammar_exercises to authenticated;

alter table public.irregular_verbs add column position smallint not null default 0;
alter table public.grammar_attempts
  add column series uuid, -- une série d'exercices faite d'affilée
  add column response_ms integer check (response_ms >= 0),
  add constraint grammar_attempts_series unique (user_id, series, exercise_id);
create index grammar_attempts_latest on public.grammar_attempts (user_id, exercise_id, attempted_at desc);

-- 1. Import, appelé par supabase/seed.sql ----------------------------------------------

-- Ce qui est retiré du contenu est archivé : des résultats peuvent encore y faire référence.
create function private.import_grammar(lessons jsonb, verbs jsonb) returns void
language plpgsql set search_path = '' as $$
begin
  insert into public.grammar_lessons (slug, title_fr, title_en, cefr_level, topic, position, content, status)
  select l.slug, l.title_fr, l.title_en, l.level, l.topic, l.position, l.content, 'published'
  from jsonb_to_recordset(lessons) as l(
    slug text, title_fr text, title_en text, level public.cefr_level, topic text, position smallint, content jsonb)
  on conflict (slug) do update set
    title_fr = excluded.title_fr, title_en = excluded.title_en, cefr_level = excluded.cefr_level,
    topic = excluded.topic, position = excluded.position, content = excluded.content, status = 'published';
  update public.grammar_lessons set status = 'archived'
  where slug not in (select l ->> 'slug' from jsonb_array_elements(lessons) l);

  insert into public.grammar_exercises
    (id, lesson_id, type, difficulty, position, prompt, answer_key, explanation_fr, status)
  select e.id, g.id, e.type, e.difficulty, e.position, e.prompt,
    jsonb_build_object('answers', e.answers), e.explanation, 'published'
  from jsonb_array_elements(lessons) l
  join public.grammar_lessons g on g.slug = l ->> 'slug'
  cross join lateral jsonb_to_recordset(l -> 'exercises') as e(
    id uuid, type text, difficulty smallint, position smallint, prompt jsonb, answers jsonb, explanation text)
  on conflict (id) do update set
    type = excluded.type, difficulty = excluded.difficulty, position = excluded.position, prompt = excluded.prompt,
    answer_key = excluded.answer_key, explanation_fr = excluded.explanation_fr, status = 'published';
  update public.grammar_exercises set status = 'archived' where id not in (
    select (e ->> 'id')::uuid from jsonb_array_elements(lessons) l, jsonb_array_elements(l -> 'exercises') e);

  insert into public.irregular_verbs
    (base_form, past_simple, past_participle, translation_fr, cefr_level, position, word_id, status)
  select v.base, v.past, v.participle, v.fr, v.level, v.position, (
      select w.id from public.vocabulary_words w
      where w.lemma = v.base and w.word_class = 'verb' and w.owner_id is null limit 1), 'published'
  from jsonb_to_recordset(verbs) as v(
    base text, past text[], participle text[], fr text, level public.cefr_level, position smallint)
  on conflict (base_form) do update set
    past_simple = excluded.past_simple, past_participle = excluded.past_participle,
    translation_fr = excluded.translation_fr, cefr_level = excluded.cefr_level,
    position = excluded.position, word_id = excluded.word_id, status = 'published';
  update public.irregular_verbs set status = 'archived'
  where base_form not in (select v ->> 'base' from jsonb_array_elements(verbs) v);
end $$;

-- 2. Résultats ----------------------------------------------------------------------------

-- Un exercice est acquis quand la dernière réponse est juste.
create view public.grammar_progress with (security_invoker = true) as
select l.id as lesson_id, l.slug, l.title_fr, l.title_en, l.cefr_level, l.position,
  l.content ->> 'section' as section,
  count(e.id)::integer as exercises,
  count(latest.is_correct)::integer as attempted,
  count(*) filter (where latest.is_correct)::integer as correct
from public.grammar_lessons l
left join public.grammar_exercises e on e.lesson_id = l.id and e.status = 'published'
left join lateral (
  select a.is_correct from public.grammar_attempts a
  where a.exercise_id = e.id and a.user_id = (select auth.uid())
  order by a.attempted_at desc limit 1
) latest on true
where l.status = 'published'
group by l.id;
grant select on public.grammar_progress to authenticated, service_role;

-- 3. Séries d'exercices ----------------------------------------------------------------------

create function private.grammar_series_size() returns integer
language sql immutable set search_path = '' as $$ select 10 $$;

-- Prochaine série : ce qui n'est pas acquis d'abord, du plus facile au plus difficile.
create function public.grammar_series(lesson text)
returns table (id uuid, type text, prompt jsonb)
language sql stable security definer set search_path = '' as $$
  select s.id, s.type, s.prompt from (
    select e.id, e.type, e.prompt, e.difficulty, e.position
    from public.grammar_lessons l
    join public.grammar_exercises e on e.lesson_id = l.id and e.status = 'published'
    left join lateral (
      select a.is_correct, a.attempted_at from public.grammar_attempts a
      where a.exercise_id = e.id and a.user_id = (select auth.uid())
      order by a.attempted_at desc limit 1
    ) latest on true
    where l.slug = lesson and l.status = 'published'
    order by coalesce(latest.is_correct, false),
      case when latest.is_correct then latest.attempted_at end,
      e.difficulty, e.position
    limit private.grammar_series_size()
  ) s
  order by s.difficulty, s.position
$$;

-- Ne tient compte ni des majuscules, ni de la ponctuation, ni des espaces en trop.
create function private.normalize_answer(answer text) returns text
language sql immutable set search_path = '' as $$
  select trim(regexp_replace(regexp_replace(translate(lower(answer), '’`', ''''''), '[.,;:!?]', '', 'g'), '\s+', ' ', 'g'))
$$;

/* Corrige une réponse, l'enregistre et renvoie la correction. Une réponse vide est « je ne sais pas ».
   La même réponse envoyée deux fois ne compte qu'une fois. */
create function public.answer_grammar_exercise(
  exercise uuid, answer text, series uuid, response_ms integer, operation uuid
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := (select auth.uid());
  target public.grammar_exercises;
  is_right boolean;
  spent integer := least(greatest(coalesce(answer_grammar_exercise.response_ms, 0), 0), 120000);
  today date;
  series_done boolean;
begin
  select (now() at time zone p.timezone)::date into today from public.profiles p where p.id = me for update;
  select e.* into target from public.grammar_exercises e
  join public.grammar_lessons l on l.id = e.lesson_id and l.status = 'published'
  where e.id = exercise and e.status = 'published';
  if today is null or target.id is null then
    raise exception 'Exercice introuvable' using errcode = 'P0002';
  end if;
  if series is null or operation is null or char_length(coalesce(answer, '')) > 300 then
    raise exception 'Réponse invalide' using errcode = '22023';
  end if;
  is_right := coalesce(exists (
    select 1 from jsonb_array_elements_text(target.answer_key -> 'answers') as accepted (text)
    where private.normalize_answer(accepted.text) = private.normalize_answer(answer)
  ), false);

  insert into public.grammar_attempts
    (user_id, exercise_id, client_operation_id, answer, is_correct, series, response_ms, attempted_at)
  values (me, exercise, operation, jsonb_build_object('text', answer), is_right,
    answer_grammar_exercise.series, spent, clock_timestamp())
  on conflict do nothing;
  if found then
    -- La série compte comme une session une fois tous ses exercices faits.
    select count(*) = least(private.grammar_series_size(), (
        select count(*) from public.grammar_exercises e
        where e.lesson_id = target.lesson_id and e.status = 'published'))
    into series_done
    from public.grammar_attempts a
    join public.grammar_exercises e on e.id = a.exercise_id and e.lesson_id = target.lesson_id
    where a.user_id = me and a.series = answer_grammar_exercise.series;

    insert into public.daily_activity (user_id, day, study_seconds, grammar_seconds, sessions)
    values (me, today, round(spent / 1000.0), round(spent / 1000.0), series_done::integer)
    on conflict (user_id, day) do update set
      study_seconds = public.daily_activity.study_seconds + excluded.study_seconds,
      grammar_seconds = public.daily_activity.grammar_seconds + excluded.grammar_seconds,
      sessions = public.daily_activity.sessions + excluded.sessions;
  end if;
  return jsonb_build_object(
    'correct', is_right,
    'expected', target.answer_key -> 'answers' ->> 0,
    'explanation', target.explanation_fr);
end $$;

grant execute on function
  public.grammar_series(text),
  public.answer_grammar_exercise(uuid, text, uuid, integer, uuid)
to authenticated;

-- Avis envoyés depuis l'application. Chacun ne lit que les siens ; l'administration les lit tous.

create table public.user_feedback (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  kind text not null check (kind in ('bug', 'content', 'idea', 'other')),
  message text not null check (char_length(message) between 3 and 2000),
  page text check (char_length(page) <= 200),
  device text check (char_length(device) <= 300),
  created_at timestamptz not null default now()
);
create index user_feedback_user on public.user_feedback (user_id, created_at desc);
create index user_feedback_recent on public.user_feedback (created_at desc);

alter table public.user_feedback enable row level security;
grant select on public.user_feedback to authenticated;
grant all on public.user_feedback to service_role;
create policy "lire ses donnees" on public.user_feedback for select to authenticated
  using (user_id = (select auth.uid()));

create function private.is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.user_roles
    where user_id = (select auth.uid()) and role = 'admin'
  )
$$;

-- Seule porte d'entrée : l'auteur vient de la session, avec 20 avis par jour au plus.
create function public.send_feedback(kind text, message text, page text, device text) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid();
begin
  if me is null then
    raise exception 'Connexion requise' using errcode = '42501';
  end if;
  -- Verrou : deux envois simultanés ne contournent pas la limite.
  perform 1 from public.profiles p where p.id = me for update;
  if (select count(*) from public.user_feedback f
      where f.user_id = me and f.created_at > now() - interval '1 day') >= 20 then
    raise exception 'Trop d''avis envoyés' using errcode = '54000';
  end if;
  insert into public.user_feedback (user_id, kind, message, page, device)
  values (me, send_feedback.kind, btrim(send_feedback.message),
    nullif(left(send_feedback.page, 200), ''), nullif(left(send_feedback.device, 300), ''));
end $$;

create function public.list_feedback()
returns table (id uuid, author text, kind text, message text, page text, device text, created_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'Réservé à l''administration' using errcode = '42501';
  end if;
  return query
    select f.id, p.display_name, f.kind, f.message, f.page, f.device, f.created_at
    from public.user_feedback f
    join public.profiles p on p.id = f.user_id
    order by f.created_at desc
    limit 500;
end $$;

revoke execute on function
  private.is_admin(), public.send_feedback(text, text, text, text), public.list_feedback()
from public, anon;
grant execute on function
  public.send_feedback(text, text, text, text), public.list_feedback()
to authenticated;

-- Essai sans compte : Supabase crée un compte « anonyme », avec les mêmes règles
-- d'accès que les autres. Il devient un vrai compte si la personne ajoute son e-mail.

-- Efface les essais que personne n'a ouverts depuis 30 jours, par petits lots.
create function private.delete_abandoned_trials(batch integer default 100) returns void
language sql security definer set search_path = '' as $$
  delete from auth.users where id in (
    select u.id from auth.users u
    where u.is_anonymous
      and u.created_at < now() - interval '30 days'
      and not exists (
        select 1 from auth.sessions s
        where s.user_id = u.id
          and coalesce(s.refreshed_at at time zone 'utc', s.created_at) > now() - interval '30 days'
      )
    limit batch
    for update skip locked
  )
$$;

-- Garde-fou contre les robots, en plus de la limite de Supabase par adresse IP :
-- au-delà de 200 essais en 24 heures, on refuse les suivants pour protéger la base.
create function private.guard_trials() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if (select count(*) from auth.users
      where is_anonymous and created_at > now() - interval '1 day') > 200 then
    raise exception 'Trop d''essais ouverts aujourd''hui' using errcode = '54000';
  end if;
  perform private.delete_abandoned_trials();
  return null;
end $$;

create trigger on_trial_created after insert on auth.users
  for each row when (new.is_anonymous) execute function private.guard_trials();

revoke execute on function private.delete_abandoned_trials(integer), private.guard_trials()
from public, anon, authenticated;

-- Ménage chaque nuit, là où le planificateur existe. Sinon, le déclencheur ci-dessus suffit.
do $$ begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.schedule(
      'effacer-les-essais-abandonnes', '17 3 * * *', 'select private.delete_abandoned_trials(1000)'
    );
  end if;
exception when others then
  raise notice 'Ménage de nuit non programmé : %', sqlerrm;
end $$;

-- L'administration distingue les avis laissés pendant un essai.
create or replace function public.list_feedback()
returns table (id uuid, author text, kind text, message text, page text, device text, created_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'Réservé à l''administration' using errcode = '42501';
  end if;
  return query
    select f.id,
      case when u.is_anonymous then coalesce(p.display_name, 'Sans prénom') || ' (essai sans compte)'
        else p.display_name end,
      f.kind, f.message, f.page, f.device, f.created_at
    from public.user_feedback f
    join public.profiles p on p.id = f.user_id
    join auth.users u on u.id = f.user_id
    order by f.created_at desc
    limit 500;
end $$;

-- Fichier généré par « npm run content:build » à partir de content/. Ne pas modifier à la main.
select private.import_vocabulary(
  $contenu$[{"key":"wordfreq","name":"wordfreq","version":"3.1.1","url":"https://github.com/rspeer/wordfreq","license":"CC BY-SA 4.0","description":"Fréquence générale : Wikipédia, sous-titres (dont SUBTLEX), presse, livres et web."},{"key":"ngsl-spoken","name":"NGSL-Spoken","version":"1.2","url":"https://www.newgeneralservicelist.com/ngsl-spoken","license":"CC BY-SA 4.0","description":"Fréquence dans l'anglais parlé. Browne, C., Culligan, B. (2013)."},{"key":"cefr-j","name":"CEFR-J Wordlist","version":"1.5","url":"https://github.com/openlanguageprofiles/olp-en-cefrj","license":"Usage libre avec citation","description":"Niveaux A1 à B2. Yukio Tono, Tokyo University of Foreign Studies."},{"key":"octanove","name":"Octanove Vocabulary Profile","version":"1.0","url":"https://github.com/openlanguageprofiles/olp-en-cefrj","license":"CC BY-SA 4.0","description":"Niveaux C1 et C2. Octanove Labs."},{"key":"britfone","name":"Britfone","version":"3.0.1","url":"https://github.com/JoseLlarena/Britfone","license":"MIT","description":"Prononciation britannique."},{"key":"cmudict","name":"CMUdict","version":"0.7b","url":"https://github.com/cmusphinx/cmudict","license":"BSD","description":"Prononciation américaine. Carnegie Mellon University."},{"key":"redaction","name":"Rédaction Oz Vocab","version":"1","url":null,"license":"Oz Vocab","description":"Textes rédigés avec l'aide d'une IA, pas encore relus par un enseignant."}]$contenu$::jsonb,
  $contenu$[{"slug":"connecteurs-logiques","label_fr":"Connecteurs logiques","position":1},{"slug":"verbes-irreguliers","label_fr":"Verbes irréguliers","position":2}]$contenu$::jsonb,
  $contenu$[
{"lemma":"the","class":"determiner","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ðə","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ðə","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":1,"per_million":53703.18},{"source":"ngsl-spoken","rank":2,"per_million":50498.86}],"senses":[{"translation":"le","alternatives":["la","les","l'"],"definition":"used before a noun when it is clear which one you mean","explanation":"Article défini, le même au masculin, au féminin, au singulier et au pluriel.","usage":"Devant un nom déjà connu ou unique : the sun, the door.","grammar":"Prononcé /ðə/ devant une consonne et /ði/ devant une voyelle.","mistakes":"Pas de « the » pour parler en général : I like music, et non « I like the music ».","regions":[],"examples":[{"en":"Close the door, please.","fr":"Ferme la porte, s'il te plaît."}],"associations":[{"kind":"collocation","en":"the same","fr":"le même, la même"},{"kind":"collocation","en":"the first","fr":"le premier, la première"}]}],"learning_rank":1},
{"lemma":"to","class":"preposition","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"tuː","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"tuː","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":2,"per_million":26915.35},{"source":"ngsl-spoken","rank":6,"per_million":28336.61}],"senses":[{"translation":"à","alternatives":["vers","en"],"definition":"in the direction of a place, person or thing","explanation":"Indique la destination d'un mouvement ou la personne qui reçoit.","usage":"go to + lieu, talk to + personne.","grammar":"Ne le confonds pas avec le « to » placé devant un verbe : I want to go.","mistakes":"Pas de « to » devant « home » après un verbe de mouvement : go home.","regions":[],"examples":[{"en":"She is flying to Sydney tomorrow.","fr":"Elle prend l'avion pour Sydney demain."}],"associations":[{"kind":"collocation","en":"from Monday to Friday","fr":"du lundi au vendredi"},{"kind":"collocation","en":"next to","fr":"à côté de"}]}],"learning_rank":2},
{"lemma":"and","class":"conjunction","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ænd","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ænd","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":3,"per_million":25703.96},{"source":"ngsl-spoken","rank":4,"per_million":31027.07}],"senses":[{"translation":"et","alternatives":[],"definition":"used to join words or parts of sentences","explanation":"Ajoute un élément à un autre.","usage":"Entre deux mots ou deux phrases. Dans une liste, avant le dernier élément.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"I'd like fish and chips.","fr":"Je voudrais un poisson-frites."}],"associations":[{"kind":"collocation","en":"and so on","fr":"et ainsi de suite"}]}],"learning_rank":3},
{"lemma":"of","class":"preposition","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ɒv","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ʌv","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":4,"per_million":25118.86},{"source":"ngsl-spoken","rank":9,"per_million":23918.35}],"senses":[{"translation":"de","alternatives":[],"definition":"used to say that something belongs to or is part of something","explanation":"Relie deux noms : partie, quantité ou contenu.","usage":"nom + of + nom : a cup of tea, the end of the film.","grammar":null,"mistakes":"Avec une personne, on préfère « 's » : my father's car, et non « the car of my father ».","regions":[],"examples":[{"en":"I'd like a cup of tea.","fr":"J'aimerais une tasse de thé."}],"associations":[{"kind":"collocation","en":"a piece of cake","fr":"une part de gâteau"},{"kind":"collocation","en":"most of","fr":"la plupart de"}]}],"learning_rank":4},
{"lemma":"a","class":"determiner","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ə","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ə","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":5,"per_million":22908.68},{"source":"ngsl-spoken","rank":7,"per_million":26519.71}],"senses":[{"translation":"un","alternatives":["une"],"definition":"used before a noun when it is not clear which one you mean, or when you mention it for the first time","explanation":"Article indéfini, pour une chose parmi d'autres. Devant un son de voyelle, il devient « an ».","usage":"a + nom singulier dénombrable : a book, an apple.","grammar":"C'est le son qui compte : an hour (h muet), a university (son « you »).","mistakes":"L'article est obligatoire devant un métier : She is a nurse.","regions":[],"examples":[{"en":"I have a dog and an old cat.","fr":"J'ai un chien et un vieux chat."}],"associations":[{"kind":"collocation","en":"a lot","fr":"beaucoup"},{"kind":"collocation","en":"a few","fr":"quelques"}]}],"learning_rank":5},
{"lemma":"in","class":"preposition","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ɪn","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ɪn","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":6,"per_million":18620.87},{"source":"ngsl-spoken","rank":15,"per_million":18173.65}],"senses":[{"translation":"dans","alternatives":["en","à"],"definition":"inside a place, an area or a period of time","explanation":"Pour un espace fermé, une ville, un pays, un mois ou une année.","usage":"in the box, in Paris, in July, in 2020, in the morning.","grammar":null,"mistakes":"On dit « at night », pas « in the night », pour parler de la nuit en général.","regions":[],"examples":[{"en":"The milk is in the fridge.","fr":"Le lait est dans le frigo."}],"associations":[{"kind":"collocation","en":"in the morning","fr":"le matin"},{"kind":"collocation","en":"in English","fr":"en anglais"}]},{"translation":"dans (un délai)","alternatives":[],"definition":"after a period of time","explanation":"Indique le temps qui reste avant un événement.","usage":"in + durée.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"The train leaves in ten minutes.","fr":"Le train part dans dix minutes."}],"associations":[{"kind":"collocation","en":"in a minute","fr":"dans une minute"}]}],"learning_rank":6},
{"lemma":"I","class":"pronoun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"aɪ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"aɪ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":7,"per_million":12302.69},{"source":"ngsl-spoken","rank":25,"per_million":5527.54}],"senses":[{"translation":"je","alternatives":["moi"],"definition":"used by the person speaking to talk about himself or herself","explanation":"Désigne la personne qui parle, comme sujet du verbe.","usage":"Toujours avant le verbe.","grammar":"Toujours en majuscule, même au milieu d'une phrase. Complément : me. Possessif : my.","mistakes":"Après une préposition, on emploie « me » : with me.","regions":[],"examples":[{"en":"My sister and I live together.","fr":"Ma sœur et moi vivons ensemble."}],"associations":[{"kind":"collocation","en":"I am","fr":"je suis"}]}],"learning_rank":7},
{"lemma":"for","class":"preposition","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"fɔː","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"fɔːr","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":9,"per_million":10232.93},{"source":"ngsl-spoken","rank":27,"per_million":8469.82}],"senses":[{"translation":"pour","alternatives":[],"definition":"used to say who gets something or what it is used for","explanation":"Indique le destinataire ou l'usage.","usage":"for + personne ou chose.","grammar":null,"mistakes":"Pour exprimer un but avec un verbe, on emploie « to » : I came to help, et non « I came for help you ».","regions":[],"examples":[{"en":"This present is for you.","fr":"Ce cadeau est pour toi."}],"associations":[{"kind":"collocation","en":"for example","fr":"par exemple"},{"kind":"collocation","en":"for free","fr":"gratuitement"}]},{"translation":"pendant","alternatives":["depuis"],"definition":"used to say how long something lasts","explanation":"Indique une durée.","usage":"for + durée. Avec le Present Perfect, il se traduit par « depuis ».","grammar":null,"mistakes":"« Since » s'emploie avec un point de départ (since 2020), « for » avec une durée (for two years).","regions":[],"examples":[{"en":"I have lived here for three years.","fr":"J'habite ici depuis trois ans."}],"associations":[{"kind":"collocation","en":"for a long time","fr":"longtemps"}]}],"learning_rank":8},
{"lemma":"that","class":"determiner","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ðæt","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ðæt","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":10,"per_million":10232.93},{"source":"ngsl-spoken","rank":12,"per_million":15146}],"senses":[{"translation":"ce","alternatives":["cet","cette (là-bas)"],"definition":"used for a person or thing that is not near you","explanation":"Désigne ce qui est éloigné, ou déjà connu de celui qui écoute.","usage":"that + nom singulier.","grammar":"Pluriel : those.","mistakes":null,"regions":[],"examples":[{"en":"Who is that man over there?","fr":"Qui est cet homme là-bas ?"}],"associations":[{"kind":"collocation","en":"that day","fr":"ce jour-là"},{"kind":"collocation","en":"at that time","fr":"à cette époque"}]}],"learning_rank":9},
{"lemma":"you","class":"pronoun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"juː","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"juː","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":11,"per_million":9549.93},{"source":"ngsl-spoken","rank":3,"per_million":23349.51}],"senses":[{"translation":"tu","alternatives":["vous","toi","te"],"definition":"used to talk to one person or to several people","explanation":"Un seul mot pour « tu » et « vous », au singulier et au pluriel.","usage":"Sujet ou complément : You are right. I see you.","grammar":"Toujours suivi d'un verbe au pluriel : you are. Possessif : your.","mistakes":null,"regions":[],"examples":[{"en":"Are you ready?","fr":"Es-tu prêt ?"}],"associations":[{"kind":"collocation","en":"thank you","fr":"merci"},{"kind":"collocation","en":"see you","fr":"à plus tard"}]},{"translation":"on","alternatives":[],"definition":"people in general","explanation":"Sert à parler des gens en général.","usage":"Sujet d'une phrase générale.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"You can swim here in summer.","fr":"On peut se baigner ici en été."}],"associations":[{"kind":"collocation","en":"you never know","fr":"on ne sait jamais"}]}],"learning_rank":10},
{"lemma":"it","class":"pronoun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ɪt","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ɪt","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":12,"per_million":8912.51},{"source":"ngsl-spoken","rank":5,"per_million":20435.84}],"senses":[{"translation":"il","alternatives":["elle","ça","le","la"],"definition":"used to talk about a thing, an animal or a situation","explanation":"Remplace une chose, un animal ou une idée déjà mentionnés.","usage":"Sujet ou complément : It is new. I like it.","grammar":"Sert aussi de sujet pour l'heure, la météo et les distances : It's raining.","mistakes":"Le sujet est obligatoire : It is cold, et non « Is cold ».","regions":[],"examples":[{"en":"Where is my phone? It's on the table.","fr":"Où est mon téléphone ? Il est sur la table."}],"associations":[{"kind":"collocation","en":"it's cold","fr":"il fait froid"},{"kind":"collocation","en":"it's five o'clock","fr":"il est cinq heures"}]}],"learning_rank":11},
{"lemma":"on","class":"preposition","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ɒn","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ɑːn","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":13,"per_million":8128.31},{"source":"ngsl-spoken","rank":23,"per_million":7812.92}],"senses":[{"translation":"sur","alternatives":[],"definition":"touching the top or the surface of something","explanation":"Indique un contact avec une surface.","usage":"on the table, on the wall.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"Your keys are on the table.","fr":"Tes clés sont sur la table."}],"associations":[{"kind":"collocation","en":"on the left","fr":"à gauche"},{"kind":"collocation","en":"on the phone","fr":"au téléphone"}]},{"translation":"le (un jour précis)","alternatives":[],"definition":"used with days and dates","explanation":"Devant un jour ou une date, « on » se traduit par « le » ou ne se traduit pas.","usage":"on + jour ou date : on Monday, on 5 May.","grammar":null,"mistakes":"Pas de « on » devant next, last et this : I'll see you next Monday.","regions":[],"examples":[{"en":"The shop is closed on Sundays.","fr":"Le magasin est fermé le dimanche."}],"associations":[{"kind":"collocation","en":"on Friday","fr":"vendredi"},{"kind":"collocation","en":"on my birthday","fr":"le jour de mon anniversaire"}]}],"learning_rank":12},
{"lemma":"with","class":"preposition","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"wɪð","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"wɪð","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":14,"per_million":7079.46},{"source":"ngsl-spoken","rank":38,"per_million":6052.93}],"senses":[{"translation":"avec","alternatives":[],"definition":"together with someone, or using something","explanation":"Indique la compagnie, l'outil ou une caractéristique.","usage":"with + personne ou objet.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"I live with my brother.","fr":"J'habite avec mon frère."}],"associations":[{"kind":"collocation","en":"with pleasure","fr":"avec plaisir"},{"kind":"antonym","en":"without","fr":"sans"}]}],"learning_rank":13},
{"lemma":"this","class":"determiner","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ðɪs","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ðɪs","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":15,"per_million":6606.93},{"source":"ngsl-spoken","rank":21,"per_million":9015.97}],"senses":[{"translation":"ce","alternatives":["cet","cette"],"definition":"used for a person or thing that is near you","explanation":"Désigne ce qui est proche de la personne qui parle, dans l'espace ou dans le temps.","usage":"this + nom singulier.","grammar":"Pluriel : these.","mistakes":"On dit « these books », pas « this books ».","regions":[],"examples":[{"en":"This coffee is too hot.","fr":"Ce café est trop chaud."}],"associations":[{"kind":"collocation","en":"this morning","fr":"ce matin"},{"kind":"collocation","en":"this week","fr":"cette semaine"}]}],"learning_rank":14},
{"lemma":"be","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"biː","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"biː","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":17,"per_million":6165.95},{"source":"ngsl-spoken","rank":1,"per_million":62378.07}],"senses":[{"translation":"être","alternatives":[],"definition":"used to say who or what someone is, or how they are","explanation":"Verbe le plus courant de l'anglais. Il décrit une identité, un état, un lieu ou un âge.","usage":"Au présent : I am, you are, he/she/it is, we are, they are. Il relie le sujet à un nom, à un adjectif ou à un lieu.","grammar":"Pas de « do » dans les questions et les négations : Are you ready? She isn't here. Passé : was, were. Participe passé : been.","mistakes":"L'âge se dit avec « be », pas avec « have » : I am 20.","regions":[],"examples":[{"en":"I am tired today.","fr":"Je suis fatigué aujourd'hui."},{"en":"She is twenty years old.","fr":"Elle a vingt ans."}],"associations":[{"kind":"collocation","en":"be late","fr":"être en retard"},{"kind":"collocation","en":"be hungry","fr":"avoir faim"},{"kind":"collocation","en":"be right","fr":"avoir raison"}]},{"translation":"auxiliaire (forme en -ing)","alternatives":[],"definition":"used with an -ing verb to talk about something happening now","explanation":"Suivi d'un verbe en -ing, « be » montre qu'une action est en train de se passer.","usage":"Sujet + am/is/are + verbe en -ing.","grammar":"C'est la construction du Present Continuous.","mistakes":null,"regions":[],"examples":[{"en":"They are watching a film.","fr":"Ils regardent un film."}],"associations":[{"kind":"collocation","en":"be going to do something","fr":"aller faire quelque chose"}]}],"learning_rank":15},
{"lemma":"have","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"hæv","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"hæv","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":20,"per_million":5128.61},{"source":"ngsl-spoken","rank":8,"per_million":18117.94}],"senses":[{"translation":"avoir","alternatives":["posséder"],"definition":"to own something, or to be with something","explanation":"Indique la possession, la famille ou une caractéristique.","usage":"Sujet + have, ou has avec he, she et it, puis un nom.","grammar":"Au présent, questions et négations avec « do » : Do you have a car? I don't have time. Passé et participe passé : had.","mistakes":"He has, jamais « he haves ».","regions":[],"examples":[{"en":"We have two children.","fr":"Nous avons deux enfants."}],"associations":[{"kind":"collocation","en":"have time","fr":"avoir le temps"},{"kind":"collocation","en":"have a cold","fr":"avoir un rhume"}]},{"translation":"prendre","alternatives":["passer"],"definition":"to eat, drink or do something","explanation":"Avec un repas, une boisson ou certaines activités, « have » remplace « prendre » ou « passer ».","usage":"Sujet + have + repas, boisson ou activité.","grammar":"Dans ce sens, la forme en -ing est possible : I'm having lunch.","mistakes":"On dit « have a shower » ou « take a shower », pas « do a shower ».","regions":[],"examples":[{"en":"I have breakfast at seven.","fr":"Je prends mon petit-déjeuner à sept heures."}],"associations":[{"kind":"collocation","en":"have lunch","fr":"déjeuner"},{"kind":"collocation","en":"have a good time","fr":"passer un bon moment"}]}],"learning_rank":16},
{"lemma":"at","class":"preposition","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"æt","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"æt","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":21,"per_million":5011.87},{"source":"ngsl-spoken","rank":40,"per_million":4993.73}],"senses":[{"translation":"à","alternatives":[],"definition":"used for an exact place or an exact time","explanation":"Indique un point précis, dans l'espace ou dans le temps.","usage":"at six o'clock, at the station, at home, at work.","grammar":null,"mistakes":"Pour une ville ou un pays, on emploie « in » : in London.","regions":[],"examples":[{"en":"Let's meet at the station at six.","fr":"Retrouvons-nous à la gare à six heures."}],"associations":[{"kind":"collocation","en":"at night","fr":"la nuit"},{"kind":"collocation","en":"at the moment","fr":"en ce moment"},{"kind":"collocation","en":"at the end","fr":"à la fin"}]}],"learning_rank":17},
{"lemma":"he","class":"pronoun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"hiː","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"hiː","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":22,"per_million":4897.79},{"source":"ngsl-spoken","rank":16,"per_million":10738.3}],"senses":[{"translation":"il","alternatives":[],"definition":"used for a man or a boy","explanation":"Remplace un homme ou un garçon dont on a déjà parlé.","usage":"Toujours sujet. Le complément est « him ».","grammar":"Au présent simple, le verbe prend -s : he works.","mistakes":"Pour une chose, on emploie « it », même si le mot est masculin en français.","regions":[],"examples":[{"en":"He is my brother.","fr":"C'est mon frère."}],"associations":[{"kind":"collocation","en":"he is","fr":"il est"}]}],"learning_rank":18},
{"lemma":"but","class":"conjunction","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["connecteurs-logiques"],"pronunciations":[{"accent":"en-GB","ipa":"bʌt","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"bʌt","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":25,"per_million":4265.8},{"source":"ngsl-spoken","rank":22,"per_million":6930.22}],"senses":[{"translation":"mais","alternatives":[],"definition":"used to add something different or surprising","explanation":"Introduit une opposition ou une limite.","usage":"Entre deux phrases ou deux adjectifs.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"It's small but comfortable.","fr":"C'est petit mais confortable."}],"associations":[{"kind":"collocation","en":"but also","fr":"mais aussi"}]}],"learning_rank":19},
{"lemma":"from","class":"preposition","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"frɒm","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"frʌm","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":26,"per_million":4265.8},{"source":"ngsl-spoken","rank":64,"per_million":3759.43}],"senses":[{"translation":"de","alternatives":["depuis"],"definition":"used to say where someone or something starts or comes from","explanation":"Indique le point de départ ou l'origine.","usage":"from + lieu, personne ou heure.","grammar":null,"mistakes":"Pour l'appartenance, on emploie « of » ou « 's » : my friend's car.","regions":[],"examples":[{"en":"I'm from France.","fr":"Je viens de France."}],"associations":[{"kind":"collocation","en":"far from","fr":"loin de"},{"kind":"collocation","en":"from time to time","fr":"de temps en temps"}]}],"learning_rank":20},
{"lemma":"my","class":"determiner","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"maɪ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"maɪ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":27,"per_million":3715.35}],"senses":[{"translation":"mon","alternatives":["ma","mes"],"definition":"belonging to me","explanation":"Possessif de la personne qui parle.","usage":"my + nom, au singulier comme au pluriel.","grammar":null,"mistakes":"Pas de « s » au pluriel : my friends.","regions":[],"examples":[{"en":"My parents live in Bordeaux.","fr":"Mes parents habitent à Bordeaux."}],"associations":[{"kind":"collocation","en":"my own","fr":"mon propre, ma propre"}]}],"learning_rank":21},
{"lemma":"or","class":"conjunction","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["connecteurs-logiques"],"pronunciations":[{"accent":"en-GB","ipa":"ɔː","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ɔːr","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":28,"per_million":3467.37},{"source":"ngsl-spoken","rank":43,"per_million":3887.1}],"senses":[{"translation":"ou","alternatives":["ou bien"],"definition":"used to give a choice","explanation":"Présente deux possibilités.","usage":"Entre deux choix. Après une négation, il se traduit par « ni ».","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"Would you like tea or coffee?","fr":"Voulez-vous du thé ou du café ?"}],"associations":[{"kind":"collocation","en":"either ... or","fr":"soit ... soit"},{"kind":"collocation","en":"or else","fr":"sinon"}]}],"learning_rank":22},
{"lemma":"we","class":"pronoun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"wiː","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"wiː","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":29,"per_million":3467.37},{"source":"ngsl-spoken","rank":14,"per_million":14058.04}],"senses":[{"translation":"nous","alternatives":["on"],"definition":"the person who is speaking and one or more other people","explanation":"Désigne un groupe qui comprend celui qui parle.","usage":"Toujours sujet, avant le verbe. Le complément est « us ».","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"We live in Perth.","fr":"Nous habitons à Perth."}],"associations":[{"kind":"collocation","en":"we are","fr":"nous sommes"}]}],"learning_rank":23},
{"lemma":"so","class":"conjunction","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["connecteurs-logiques"],"pronunciations":[{"accent":"en-GB","ipa":"səʊ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"soʊ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":33,"per_million":3311.31},{"source":"ngsl-spoken","rank":20,"per_million":6112.59}],"senses":[{"translation":"donc","alternatives":["alors"],"definition":"used to say that something is the result of something else","explanation":"Introduit une conséquence, souvent à l'oral.","usage":"Entre deux phrases, après une virgule.","grammar":null,"mistakes":"Ne confonds pas avec « so » + adjectif, qui signifie « si, tellement ».","regions":[],"examples":[{"en":"It was raining, so we stayed at home.","fr":"Il pleuvait, donc nous sommes restés à la maison."}],"associations":[{"kind":"collocation","en":"and so","fr":"et donc"}]}],"learning_rank":24},
{"lemma":"they","class":"pronoun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ðeɪ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ðeɪ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":35,"per_million":3162.28},{"source":"ngsl-spoken","rank":13,"per_million":13785.39}],"senses":[{"translation":"ils","alternatives":["elles"],"definition":"used for two or more people, animals or things","explanation":"La même forme sert pour le masculin et le féminin, les personnes et les choses.","usage":"Toujours sujet. Le complément est « them ».","grammar":"S'emploie aussi pour une seule personne dont on ne précise pas le genre.","mistakes":null,"regions":[],"examples":[{"en":"They are at the beach.","fr":"Ils sont à la plage."}],"associations":[{"kind":"collocation","en":"they are","fr":"ils sont ; elles sont"}]}],"learning_rank":25},
{"lemma":"if","class":"conjunction","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["connecteurs-logiques"],"pronunciations":[{"accent":"en-GB","ipa":"ɪf","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ɪf","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":37,"per_million":2951.21},{"source":"ngsl-spoken","rank":39,"per_million":3904.41}],"senses":[{"translation":"si","alternatives":[],"definition":"used to say that one thing depends on another","explanation":"Introduit une condition.","usage":"If + condition, puis le résultat, ou l'inverse sans virgule.","grammar":"Pour le futur, on met le présent après if : If it rains, I'll stay.","mistakes":"Pas de « will » juste après if, dans une condition.","regions":[],"examples":[{"en":"If you're cold, close the window.","fr":"Si tu as froid, ferme la fenêtre."}],"associations":[{"kind":"collocation","en":"if you want","fr":"si tu veux"}]}],"learning_rank":26},
{"lemma":"like","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"laɪk","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"laɪk","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":42,"per_million":2570.4},{"source":"ngsl-spoken","rank":29,"per_million":4190.62}],"senses":[{"translation":"aimer","alternatives":["aimer bien"],"definition":"to think that someone or something is nice","explanation":"Exprime un goût ou une sympathie. C'est moins fort que « love ».","usage":"like + nom, ou like + verbe en -ing.","grammar":"Would like (I'd like) sert à demander poliment : I'd like a coffee.","mistakes":"L'adverbe se place à la fin : I like tea very much, et non « I like very much tea ».","regions":[],"examples":[{"en":"I like cooking.","fr":"J'aime cuisiner."}],"associations":[{"kind":"collocation","en":"like doing something","fr":"aimer faire quelque chose"},{"kind":"collocation","en":"would like","fr":"aimerait, voudrait"}]}],"learning_rank":27},
{"lemma":"about","class":"preposition","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"əˈbaʊt","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"əˈbaʊt","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":43,"per_million":2511.89},{"source":"ngsl-spoken","rank":42,"per_million":4829.99}],"senses":[{"translation":"au sujet de","alternatives":["de"],"definition":"on the subject of","explanation":"Indique le sujet d'un livre, d'une discussion ou d'une pensée.","usage":"Verbe ou nom + about + sujet.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"This book is about Australia.","fr":"Ce livre parle de l'Australie."}],"associations":[{"kind":"collocation","en":"think about","fr":"penser à"}]}],"learning_rank":28},
{"lemma":"what","class":"pronoun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"wɒt","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"wʌt","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":46,"per_million":2398.83},{"source":"ngsl-spoken","rank":34,"per_million":4873.06}],"senses":[{"translation":"que","alternatives":["quoi","qu'est-ce que"],"definition":"used to ask for information about something","explanation":"Sert à interroger sur une chose, une action ou une idée.","usage":"What + auxiliaire + sujet + verbe ?","grammar":"« What » devant un nom signifie « quel » : What time is it?","mistakes":null,"regions":[],"examples":[{"en":"What do you want to eat?","fr":"Qu'est-ce que tu veux manger ?"}],"associations":[{"kind":"collocation","en":"What about you?","fr":"Et toi ?"},{"kind":"collocation","en":"What happened?","fr":"Que s'est-il passé ?"}]}],"learning_rank":29},
{"lemma":"when","class":"adverb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"wen","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"wen","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":48,"per_million":2344.23},{"source":"ngsl-spoken","rank":57,"per_million":2832.66}],"senses":[{"translation":"quand","alternatives":[],"definition":"used to ask about the time something happens","explanation":"Sert à interroger sur un moment.","usage":"When + auxiliaire + sujet + verbe ?","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"When does the film start?","fr":"Quand commence le film ?"}],"associations":[{"kind":"collocation","en":"since when","fr":"depuis quand"}]}],"learning_rank":30},
{"lemma":"do","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"duː","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"duː","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":50,"per_million":2238.72},{"source":"ngsl-spoken","rank":10,"per_million":13493.91}],"senses":[{"translation":"faire","alternatives":[],"definition":"to perform an action or an activity","explanation":"S'emploie pour une activité, une tâche ou un travail, sans préciser le résultat.","usage":"Sujet + do, ou does avec he, she et it, puis l'activité.","grammar":"Passé : did. Participe passé : done.","mistakes":"Ne confonds pas avec « make », qui signifie plutôt fabriquer : do your homework, make a cake.","regions":[],"examples":[{"en":"What are you doing this weekend?","fr":"Qu'est-ce que tu fais ce week-end ?"}],"associations":[{"kind":"collocation","en":"do your homework","fr":"faire ses devoirs"},{"kind":"collocation","en":"do the dishes","fr":"faire la vaisselle"}]},{"translation":"auxiliaire (questions et négations)","alternatives":[],"definition":"used to make questions and negative sentences","explanation":"Dans ce rôle, « do » ne se traduit pas. Il sert à construire la question ou la négation.","usage":"Question : do/does + sujet + verbe. Négation : don't/doesn't + verbe.","grammar":"Le verbe qui suit reste à la base verbale : Does she work? et non « Does she works? ».","mistakes":null,"regions":[],"examples":[{"en":"Do you like coffee?","fr":"Est-ce que tu aimes le café ?"}],"associations":[{"kind":"collocation","en":"don't worry","fr":"ne t'inquiète pas"}]}],"learning_rank":31},
{"lemma":"who","class":"pronoun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"huː","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"huː","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":53,"per_million":2187.76},{"source":"ngsl-spoken","rank":78,"per_million":2828.51}],"senses":[{"translation":"qui","alternatives":[],"definition":"used to ask about a person","explanation":"Sert à interroger sur une personne.","usage":"Quand « who » est le sujet, pas de « do » : Who lives here?","grammar":null,"mistakes":"Ne confonds pas « who's » (who is) et « whose » (à qui).","regions":[],"examples":[{"en":"Who is your favourite singer?","fr":"Qui est ton chanteur préféré ?"}],"associations":[{"kind":"collocation","en":"Who knows?","fr":"Qui sait ?"}]}],"learning_rank":32},
{"lemma":"there","class":"adverb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ðeə","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ðer","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":57,"per_million":2041.74},{"source":"ngsl-spoken","rank":30,"per_million":5234.66}],"senses":[{"translation":"là","alternatives":["là-bas"],"definition":"in or to that place","explanation":"Désigne un lieu éloigné ou déjà cité.","usage":"En fin de phrase, ou après « over » pour montrer un lieu.","grammar":"« There is » et « there are » signifient « il y a ».","mistakes":"Ne confonds pas avec « their » (leur) ni « they're » (ils sont).","regions":[],"examples":[{"en":"Put it there, please.","fr":"Mets-le là, s'il te plaît."}],"associations":[{"kind":"collocation","en":"over there","fr":"là-bas"},{"kind":"antonym","en":"here","fr":"ici"}]}],"learning_rank":33},
{"lemma":"time","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"taɪm","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"taɪm","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":60,"per_million":1949.84},{"source":"ngsl-spoken","rank":65,"per_million":2391.39}],"senses":[{"translation":"temps","alternatives":["heure"],"definition":"what we measure in minutes, hours and days","explanation":"Désigne la durée ou l'heure. Le temps qu'il fait se dit « weather ».","usage":"Souvent sans article dans le sens de durée : I don't have time.","grammar":"Indénombrable dans le sens de durée : much time, a lot of time.","mistakes":null,"regions":[],"examples":[{"en":"What time is it?","fr":"Quelle heure est-il ?"}],"associations":[{"kind":"collocation","en":"on time","fr":"à l'heure"},{"kind":"collocation","en":"spend time","fr":"passer du temps"}]},{"translation":"fois","alternatives":[],"definition":"an occasion when something happens","explanation":"Sert à compter des occasions.","usage":"How many times? Au-delà de deux : three times, four times.","grammar":"Dénombrable dans ce sens. On dit « once » pour une fois et « twice » pour deux fois.","mistakes":null,"regions":[],"examples":[{"en":"I've been to London three times.","fr":"Je suis allé à Londres trois fois."}],"associations":[{"kind":"collocation","en":"the first time","fr":"la première fois"},{"kind":"collocation","en":"every time","fr":"chaque fois"}]}],"learning_rank":34},
{"lemma":"get","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"ɡet","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ɡet","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":61,"per_million":1905.46},{"source":"ngsl-spoken","rank":18,"per_million":5853.25}],"senses":[{"translation":"obtenir","alternatives":["recevoir","aller chercher"],"definition":"to receive, buy or find something","explanation":"Verbe très courant à l'oral, dont le sens dépend du mot qui suit. Ici, une chose arrive en ta possession.","usage":"get + nom.","grammar":"Passé : got. Participe passé : got, ou gotten en anglais américain.","mistakes":null,"regions":[],"examples":[{"en":"I got your message.","fr":"J'ai reçu ton message."}],"associations":[{"kind":"collocation","en":"get a job","fr":"trouver un travail"},{"kind":"collocation","en":"get a ticket","fr":"se procurer un billet"}]},{"translation":"devenir","alternatives":[],"definition":"to become","explanation":"Suivi d'un adjectif, « get » exprime un changement d'état.","usage":"get + adjectif.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"It's getting dark.","fr":"Il commence à faire nuit."}],"associations":[{"kind":"collocation","en":"get tired","fr":"se fatiguer"},{"kind":"collocation","en":"get married","fr":"se marier"}]},{"translation":"arriver","alternatives":[],"definition":"to arrive at a place","explanation":"Suivi d'un lieu, « get » signifie y arriver.","usage":"get + to + lieu, sans « to » devant home, here et there.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"What time did you get home?","fr":"À quelle heure es-tu rentré ?"}],"associations":[{"kind":"collocation","en":"get to work","fr":"arriver au travail"}]}],"learning_rank":35},
{"lemma":"she","class":"pronoun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ʃiː","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ʃiː","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":64,"per_million":1819.7},{"source":"ngsl-spoken","rank":33,"per_million":4243.7}],"senses":[{"translation":"elle","alternatives":[],"definition":"used for a woman or a girl","explanation":"Remplace une femme ou une fille dont on a déjà parlé.","usage":"Toujours sujet. Le complément est « her ».","grammar":"Au présent simple, le verbe prend -s : she works.","mistakes":"Pour une chose, on emploie « it », même si le mot est féminin en français.","regions":[],"examples":[{"en":"She works in a hospital.","fr":"Elle travaille dans un hôpital."}],"associations":[{"kind":"collocation","en":"she is","fr":"elle est"}]}],"learning_rank":36},
{"lemma":"new","class":"adjective","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"njuː","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"nuː","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":65,"per_million":1778.28},{"source":"ngsl-spoken","rank":177,"per_million":944.32}],"senses":[{"translation":"nouveau","alternatives":["neuf"],"definition":"made, bought or started a short time ago","explanation":"Un seul mot pour « neuf » et « nouveau ».","usage":"Avant le nom, ou après « be ».","grammar":"Comparatif : newer. Superlatif : the newest.","mistakes":null,"regions":[],"examples":[{"en":"I started a new job last week.","fr":"J'ai commencé un nouveau travail la semaine dernière."}],"associations":[{"kind":"collocation","en":"brand new","fr":"tout neuf"},{"kind":"antonym","en":"old","fr":"vieux, ancien"}]}],"learning_rank":37},
{"lemma":"people","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈpiːpəl","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈpiːpəl","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":66,"per_million":1778.28},{"source":"ngsl-spoken","rank":66,"per_million":3415.01}],"senses":[{"translation":"gens","alternatives":["personnes"],"definition":"more than one person","explanation":"C'est le pluriel courant de « person ».","usage":"Toujours suivi d'un verbe au pluriel : People are friendly here.","grammar":"Pas de « s » dans ce sens : two people.","mistakes":"On dit « people are », pas « people is ».","regions":[],"examples":[{"en":"There were many people on the beach.","fr":"Il y avait beaucoup de monde sur la plage."}],"associations":[{"kind":"collocation","en":"young people","fr":"les jeunes"},{"kind":"collocation","en":"a lot of people","fr":"beaucoup de gens"}]}],"learning_rank":38},
{"lemma":"how","class":"adverb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"haʊ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"haʊ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":67,"per_million":1737.8},{"source":"ngsl-spoken","rank":84,"per_million":1669.39}],"senses":[{"translation":"comment","alternatives":[],"definition":"used to ask about the way something is done, or about someone's health","explanation":"Sert à interroger sur la manière ou sur l'état.","usage":"How + auxiliaire + sujet + verbe ? Avec un adjectif, il signifie « à quel point » : How old, how far.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"How do you spell your name?","fr":"Comment s'écrit ton nom ?"}],"associations":[{"kind":"collocation","en":"how much","fr":"combien (indénombrable, prix)"},{"kind":"collocation","en":"how many","fr":"combien (dénombrable)"},{"kind":"collocation","en":"how often","fr":"à quelle fréquence"}]}],"learning_rank":39},
{"lemma":"some","class":"determiner","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"sʌm","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"sʌm","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":69,"per_million":1584.89},{"source":"ngsl-spoken","rank":62,"per_million":2666.38}],"senses":[{"translation":"du","alternatives":["de la","des","quelques"],"definition":"an amount or number that is not exact","explanation":"Une quantité indéfinie.","usage":"some + indénombrable ou pluriel, surtout dans les phrases affirmatives.","grammar":"Dans une question, « some » s'emploie pour offrir ou demander : Would you like some tea?","mistakes":"Dans une négation, on emploie « any » : I don't have any milk.","regions":[],"examples":[{"en":"We need some bread.","fr":"Il nous faut du pain."}],"associations":[{"kind":"collocation","en":"some people","fr":"certaines personnes"},{"kind":"collocation","en":"some more","fr":"encore un peu"}]}],"learning_rank":40},
{"lemma":"also","class":"adverb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈɔːlsəʊ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈɔːlsoʊ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":70,"per_million":1548.82},{"source":"ngsl-spoken","rank":142,"per_million":1151.51}],"senses":[{"translation":"aussi","alternatives":["également"],"definition":"in addition","explanation":"Ajoute une information.","usage":"Avant le verbe principal, mais après « be ».","grammar":null,"mistakes":"En fin de phrase, on préfère « too ».","regions":[],"examples":[{"en":"She also speaks French.","fr":"Elle parle aussi français."}],"associations":[{"kind":"collocation","en":"not only, but also","fr":"non seulement, mais aussi"},{"kind":"synonym","en":"too","fr":"aussi"}]}],"learning_rank":41},
{"lemma":"now","class":"adverb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"naʊ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"naʊ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":72,"per_million":1513.56},{"source":"ngsl-spoken","rank":61,"per_million":2751.82}],"senses":[{"translation":"maintenant","alternatives":[],"definition":"at this time","explanation":"Le moment présent.","usage":"En début ou en fin de phrase. Souvent avec le Present Continuous.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"I'm busy now.","fr":"Je suis occupé maintenant."}],"associations":[{"kind":"collocation","en":"right now","fr":"tout de suite, en ce moment"},{"kind":"collocation","en":"from now on","fr":"désormais"}]}],"learning_rank":42},
{"lemma":"good","class":"adjective","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ɡʊd","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ɡʊd","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":78,"per_million":1318.26},{"source":"ngsl-spoken","rank":63,"per_million":2180.9}],"senses":[{"translation":"bon","alternatives":["bien"],"definition":"of a high quality, or nice","explanation":"Qualifie ce qui est de qualité, agréable ou utile.","usage":"Avant le nom, ou après « be ».","grammar":"Comparatif : better. Superlatif : the best. L'adverbe est « well ».","mistakes":"On dit « She speaks English well », pas « She speaks English good ».","regions":[],"examples":[{"en":"This is a good restaurant.","fr":"C'est un bon restaurant."}],"associations":[{"kind":"collocation","en":"good at something","fr":"doué en quelque chose"},{"kind":"collocation","en":"a good idea","fr":"une bonne idée"},{"kind":"antonym","en":"bad","fr":"mauvais"}]}],"learning_rank":43},
{"lemma":"after","class":"preposition","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈɑːftə","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈæftər","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":80,"per_million":1288.25},{"source":"ngsl-spoken","rank":157,"per_million":882.93}],"senses":[{"translation":"après","alternatives":[],"definition":"later than something","explanation":"Situe un moment à la suite d'un autre.","usage":"After + nom, ou after + verbe en -ing.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"We can go out after lunch.","fr":"Nous pouvons sortir après le déjeuner."}],"associations":[{"kind":"collocation","en":"after school","fr":"après l'école"},{"kind":"antonym","en":"before","fr":"avant"}]}],"learning_rank":44},
{"lemma":"know","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"nəʊ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"noʊ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":84,"per_million":1258.93},{"source":"ngsl-spoken","rank":17,"per_million":6683}],"senses":[{"translation":"savoir","alternatives":["connaître"],"definition":"to have information in your mind, or to be familiar with a person or place","explanation":"Un seul verbe anglais pour « savoir » et « connaître ».","usage":"know + nom, know + that + phrase, ou know how to + verbe.","grammar":"Passé : knew. Participe passé : known. Pas de forme en -ing : I know, et non « I am knowing ».","mistakes":"Le « k » ne se prononce pas.","regions":[],"examples":[{"en":"Do you know her name?","fr":"Connais-tu son nom ?"},{"en":"I know how to swim.","fr":"Je sais nager."}],"associations":[{"kind":"collocation","en":"I don't know","fr":"je ne sais pas"},{"kind":"collocation","en":"know how to do something","fr":"savoir faire quelque chose"}]}],"learning_rank":45},
{"lemma":"see","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"siː","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"siː","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":85,"per_million":1258.93},{"source":"ngsl-spoken","rank":54,"per_million":2625.08}],"senses":[{"translation":"voir","alternatives":[],"definition":"to notice something with your eyes","explanation":"Ce que les yeux perçoivent, sans effort particulier.","usage":"see + nom. Souvent avec « can » : I can see the sea.","grammar":"Passé : saw. Participe passé : seen.","mistakes":"Pour une action volontaire, on emploie « look at » ou « watch » : watch TV, et non « see TV ».","regions":[],"examples":[{"en":"I can see the beach from my window.","fr":"Je vois la plage depuis ma fenêtre."}],"associations":[{"kind":"collocation","en":"see a doctor","fr":"voir un médecin"},{"kind":"collocation","en":"see a film","fr":"voir un film"}]},{"translation":"comprendre","alternatives":[],"definition":"to understand","explanation":"À l'oral, « I see » montre qu'on a compris.","usage":"Seul dans « I see », ou suivi d'une explication.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"I see what you mean.","fr":"Je vois ce que tu veux dire."}],"associations":[{"kind":"collocation","en":"I see","fr":"je vois, je comprends"}]}],"learning_rank":46},
{"lemma":"make","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"meɪk","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"meɪk","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":87,"per_million":1202.26},{"source":"ngsl-spoken","rank":69,"per_million":2442.42}],"senses":[{"translation":"faire","alternatives":["fabriquer","préparer"],"definition":"to create or prepare something","explanation":"S'emploie quand l'action produit un résultat : un objet, un repas, un bruit.","usage":"make + nom.","grammar":"Passé et participe passé : made.","mistakes":"Ne confonds pas avec « do », pour une activité ou une tâche : make dinner, do the shopping.","regions":[],"examples":[{"en":"He is making dinner.","fr":"Il prépare le dîner."}],"associations":[{"kind":"collocation","en":"make a cake","fr":"faire un gâteau"},{"kind":"collocation","en":"make a mistake","fr":"faire une erreur"},{"kind":"collocation","en":"make a decision","fr":"prendre une décision"}]},{"translation":"rendre","alternatives":["faire (provoquer)"],"definition":"to cause someone or something to feel or do something","explanation":"Indique la cause d'un sentiment ou d'une réaction.","usage":"make + personne + adjectif, ou make + personne + verbe.","grammar":"Le verbe qui suit n'a pas de « to » : You make me laugh.","mistakes":null,"regions":[],"examples":[{"en":"This song makes me happy.","fr":"Cette chanson me rend heureux."}],"associations":[{"kind":"collocation","en":"make someone laugh","fr":"faire rire quelqu'un"}]}],"learning_rank":47},
{"lemma":"think","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"θɪŋk","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"θɪŋk","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":89,"per_million":1202.26},{"source":"ngsl-spoken","rank":28,"per_million":5590.98}],"senses":[{"translation":"penser","alternatives":["croire"],"definition":"to have an opinion or an idea","explanation":"Sert à donner son avis ou à parler de ce qu'on a en tête.","usage":"think + (that) + phrase pour une opinion ; think about + nom ou verbe en -ing pour une réflexion.","grammar":"Passé et participe passé : thought.","mistakes":"« Penser à » se dit « think about » ou « think of », pas « think to ».","regions":[],"examples":[{"en":"I think it's a good idea.","fr":"Je pense que c'est une bonne idée."}],"associations":[{"kind":"collocation","en":"I think so","fr":"je crois que oui"},{"kind":"collocation","en":"think about something","fr":"penser à quelque chose"}]}],"learning_rank":48},
{"lemma":"want","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"wɒnt","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"wɑːnt","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":96,"per_million":1096.48},{"source":"ngsl-spoken","rank":59,"per_million":2375.4}],"senses":[{"translation":"vouloir","alternatives":[],"definition":"to feel that you would like to have or do something","explanation":"Exprime un désir de façon directe.","usage":"want + nom, ou want + to + verbe. Pour demander poliment, on préfère « I would like ».","grammar":"want + personne + to + verbe : I want you to come.","mistakes":"« Je veux que tu viennes » ne se dit pas « I want that you come ».","regions":[],"examples":[{"en":"I want to learn English.","fr":"Je veux apprendre l'anglais."}],"associations":[{"kind":"collocation","en":"want to do something","fr":"vouloir faire quelque chose"}]}],"learning_rank":49},
{"lemma":"because","class":"conjunction","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["connecteurs-logiques"],"pronunciations":[{"accent":"en-GB","ipa":"bɪˈkɒz","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"bɪˈkɔːz","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":97,"per_million":1071.52},{"source":"ngsl-spoken","rank":47,"per_million":2915.47}],"senses":[{"translation":"parce que","alternatives":["car"],"definition":"used to give a reason","explanation":"Répond à la question « why? ».","usage":"because + sujet + verbe.","grammar":"Devant un nom seul, on emploie « because of » : because of the rain.","mistakes":"On ne dit pas « because the rain ».","regions":[],"examples":[{"en":"I'm tired because I worked late.","fr":"Je suis fatigué parce que j'ai travaillé tard."}],"associations":[{"kind":"collocation","en":"because of","fr":"à cause de"}]}],"learning_rank":50},
{"lemma":"go","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"ɡəʊ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ɡoʊ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":98,"per_million":1071.52},{"source":"ngsl-spoken","rank":19,"per_million":6548.15}],"senses":[{"translation":"aller","alternatives":["partir"],"definition":"to move or travel to another place","explanation":"Exprime un déplacement vers un autre endroit que celui où l'on est.","usage":"go + to + lieu : go to school. Pas de « to » devant home, here et there.","grammar":"Passé : went. Participe passé : gone. Pour une activité : go + verbe en -ing (go swimming).","mistakes":"On dit « go home », pas « go to home ».","regions":[],"examples":[{"en":"I go to work by bus.","fr":"Je vais au travail en bus."}],"associations":[{"kind":"collocation","en":"go home","fr":"rentrer chez soi"},{"kind":"collocation","en":"go shopping","fr":"faire les magasins"},{"kind":"collocation","en":"go to bed","fr":"aller se coucher"}]}],"learning_rank":51},
{"lemma":"way","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"weɪ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"weɪ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":101,"per_million":1023.29},{"source":"ngsl-spoken","rank":90,"per_million":1679.82}],"senses":[{"translation":"façon","alternatives":["manière"],"definition":"how you do something","explanation":"La manière de faire une chose.","usage":"the way to + verbe, a way of + verbe en -ing.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"This is the best way to learn.","fr":"C'est la meilleure façon d'apprendre."}],"associations":[{"kind":"collocation","en":"in this way","fr":"de cette façon"}]},{"translation":"chemin","alternatives":["direction"],"definition":"the road or path you take to get somewhere","explanation":"L'itinéraire pour aller quelque part.","usage":"the way to + lieu.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"Can you tell me the way to the station?","fr":"Pouvez-vous m'indiquer le chemin de la gare ?"}],"associations":[{"kind":"collocation","en":"on the way","fr":"en chemin"},{"kind":"collocation","en":"lose your way","fr":"se perdre"}]}],"learning_rank":52},
{"lemma":"very","class":"adverb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈveri","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈveri","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":106,"per_million":1000},{"source":"ngsl-spoken","rank":67,"per_million":2624.72}],"senses":[{"translation":"très","alternatives":[],"definition":"used to make an adjective or adverb stronger","explanation":"Renforce un adjectif ou un adverbe.","usage":"very + adjectif ou adverbe. Avec un verbe : very much, à la fin.","grammar":null,"mistakes":"On ne dit pas « I very like » mais « I really like » ou « I like it very much ».","regions":[],"examples":[{"en":"The water is very cold.","fr":"L'eau est très froide."}],"associations":[{"kind":"collocation","en":"very much","fr":"beaucoup"},{"kind":"collocation","en":"very well","fr":"très bien"}]}],"learning_rank":53},
{"lemma":"where","class":"adverb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"weə","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"wer","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":107,"per_million":1000},{"source":"ngsl-spoken","rank":81,"per_million":1600.35}],"senses":[{"translation":"où","alternatives":[],"definition":"used to ask about a place","explanation":"Sert à interroger sur un lieu.","usage":"Where + auxiliaire + sujet + verbe ?","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"Where do you live?","fr":"Où habites-tu ?"}],"associations":[{"kind":"collocation","en":"Where are you from?","fr":"D'où viens-tu ?"}]}],"learning_rank":54},
{"lemma":"here","class":"adverb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"hɪə","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"hiːr","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":111,"per_million":933.25},{"source":"ngsl-spoken","rank":73,"per_million":1962.44}],"senses":[{"translation":"ici","alternatives":[],"definition":"in or to this place","explanation":"L'endroit où se trouve la personne qui parle.","usage":"Après le verbe, sans « to » : Come here.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"I've worked here since May.","fr":"Je travaille ici depuis mai."}],"associations":[{"kind":"collocation","en":"Here you are","fr":"tenez, voilà"},{"kind":"antonym","en":"there","fr":"là, là-bas"}]}],"learning_rank":55},
{"lemma":"need","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"niːd","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"niːd","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":112,"per_million":933.25},{"source":"ngsl-spoken","rank":98,"per_million":1157.93}],"senses":[{"translation":"avoir besoin de","alternatives":[],"definition":"to have to have something because it is necessary","explanation":"Exprime une nécessité.","usage":"need + nom, ou need + to + verbe.","grammar":"Pas de « of » : I need help. La forme en -ing ne s'emploie pas dans ce sens.","mistakes":"On ne dit pas « I have need of ».","regions":[],"examples":[{"en":"I need a new phone.","fr":"J'ai besoin d'un nouveau téléphone."}],"associations":[{"kind":"collocation","en":"need help","fr":"avoir besoin d'aide"},{"kind":"collocation","en":"need to do something","fr":"avoir besoin de faire quelque chose"}]}],"learning_rank":56},
{"lemma":"right","class":"adjective","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"raɪt","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"raɪt","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":115,"per_million":912.01},{"source":"ngsl-spoken","rank":48,"per_million":2627.03}],"senses":[{"translation":"juste","alternatives":["correct"],"definition":"correct or true","explanation":"Qui est exact ou qui convient.","usage":"be right : avoir raison.","grammar":null,"mistakes":"« Tu as raison » se dit « You are right », pas « You have right ».","regions":[],"examples":[{"en":"That's the right answer.","fr":"C'est la bonne réponse."}],"associations":[{"kind":"collocation","en":"be right","fr":"avoir raison"},{"kind":"antonym","en":"wrong","fr":"faux"}]},{"translation":"droit","alternatives":["de droite"],"definition":"on the side of the body away from the heart","explanation":"Le côté opposé à la gauche.","usage":"Avant le nom : my right hand.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"She writes with her right hand.","fr":"Elle écrit de la main droite."}],"associations":[{"kind":"collocation","en":"on the right side","fr":"du côté droit"},{"kind":"antonym","en":"left","fr":"gauche"}]}],"learning_rank":57},
{"lemma":"work","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"wɜːk","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"wɜːrk","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":116,"per_million":912.01},{"source":"ngsl-spoken","rank":76,"per_million":1702.31}],"senses":[{"translation":"travail","alternatives":[],"definition":"the job you do, or the place where you do it","explanation":"L'activité professionnelle, l'effort, ou le lieu de travail.","usage":"at work : au travail. Go to work, sans « the ».","grammar":"Indénombrable : some work, et non « a work ». Pour un emploi : a job.","mistakes":null,"regions":[],"examples":[{"en":"I finish work at five.","fr":"Je finis le travail à dix-sept heures."}],"associations":[{"kind":"collocation","en":"go to work","fr":"aller au travail"},{"kind":"collocation","en":"hard work","fr":"un travail difficile, des efforts"}]}],"learning_rank":58},
{"lemma":"work","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"wɜːk","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"wɜːrk","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":116,"per_million":912.01},{"source":"ngsl-spoken","rank":76,"per_million":1702.31}],"senses":[{"translation":"travailler","alternatives":[],"definition":"to do a job, especially to earn money","explanation":"Exercer une activité professionnelle ou fournir un effort.","usage":"work + for + employeur ; work + as + a + métier ; work + in + lieu ou secteur.","grammar":null,"mistakes":"Devant un métier, il faut « a » : I work as a waiter.","regions":[],"examples":[{"en":"He works in a restaurant.","fr":"Il travaille dans un restaurant."}],"associations":[{"kind":"collocation","en":"work hard","fr":"travailler dur"},{"kind":"collocation","en":"work from home","fr":"travailler de chez soi"}]},{"translation":"fonctionner","alternatives":["marcher"],"definition":"to operate correctly","explanation":"Pour une machine ou une solution, « work » veut dire que ça marche.","usage":"Chose + work.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"My phone doesn't work.","fr":"Mon téléphone ne marche pas."}],"associations":[{"kind":"collocation","en":"it works","fr":"ça marche"}]}],"learning_rank":59},
{"lemma":"year","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"jɪə","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"jɪr","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":117,"per_million":912.01},{"source":"ngsl-spoken","rank":86,"per_million":2183.84}],"senses":[{"translation":"an","alternatives":["année"],"definition":"a period of twelve months","explanation":"Un seul mot anglais pour « an » et « année ».","usage":"Pour l'âge : I'm thirty years old. Pour une date : in the year 2000.","grammar":"Pas de « s » quand le mot sert d'adjectif : a two-year contract.","mistakes":null,"regions":[],"examples":[{"en":"I moved here two years ago.","fr":"J'ai emménagé ici il y a deux ans."}],"associations":[{"kind":"collocation","en":"last year","fr":"l'année dernière"},{"kind":"collocation","en":"Happy New Year","fr":"bonne année"}]}],"learning_rank":60},
{"lemma":"day","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"deɪ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"deɪ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":120,"per_million":891.25},{"source":"ngsl-spoken","rank":106,"per_million":1254.33}],"senses":[{"translation":"jour","alternatives":["journée"],"definition":"a period of 24 hours, or the time when it is light","explanation":"Désigne le jour du calendrier ou la partie claire de la journée.","usage":"Avec « on » pour un jour précis : on Monday, on my first day.","grammar":"Pluriel : days.","mistakes":null,"regions":[],"examples":[{"en":"Have a nice day!","fr":"Bonne journée !"}],"associations":[{"kind":"collocation","en":"every day","fr":"tous les jours"},{"kind":"collocation","en":"all day","fr":"toute la journée"},{"kind":"collocation","en":"day off","fr":"jour de congé"}]}],"learning_rank":61},
{"lemma":"too","class":"adverb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"tuː","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"tuː","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":121,"per_million":891.25},{"source":"ngsl-spoken","rank":115,"per_million":795.11}],"senses":[{"translation":"aussi","alternatives":[],"definition":"in addition, as well","explanation":"Ajoute une personne ou une chose à la même idée.","usage":"En fin de phrase.","grammar":null,"mistakes":"Dans une phrase négative, on emploie « either » : I don't like it either.","regions":[],"examples":[{"en":"I'm hungry too.","fr":"Moi aussi, j'ai faim."}],"associations":[{"kind":"collocation","en":"me too","fr":"moi aussi"}]},{"translation":"trop","alternatives":[],"definition":"more than is good or more than you want","explanation":"Indique un excès, souvent un problème.","usage":"Too + adjectif ou adverbe.","grammar":"Avec un nom : too much + indénombrable, too many + pluriel.","mistakes":"« Too » n'est pas « very » : too hot veut dire trop chaud.","regions":[],"examples":[{"en":"This bag is too heavy.","fr":"Ce sac est trop lourd."}],"associations":[{"kind":"collocation","en":"too late","fr":"trop tard"}]}],"learning_rank":62},
{"lemma":"before","class":"preposition","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"bɪˈfɔː","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"bɪˈfɔːr","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":123,"per_million":851.14},{"source":"ngsl-spoken","rank":133,"per_million":811.75}],"senses":[{"translation":"avant","alternatives":[],"definition":"earlier than something","explanation":"Situe un moment plus tôt qu'un autre.","usage":"Before + nom, ou before + verbe en -ing.","grammar":null,"mistakes":"Devant un lieu, on dit « in front of », pas « before ».","regions":[],"examples":[{"en":"Wash your hands before dinner.","fr":"Lave-toi les mains avant le dîner."}],"associations":[{"kind":"collocation","en":"before work","fr":"avant le travail"},{"kind":"antonym","en":"after","fr":"après"}]}],"learning_rank":63},
{"lemma":"take","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"teɪk","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"teɪk","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":128,"per_million":831.76},{"source":"ngsl-spoken","rank":72,"per_million":2110.76}],"senses":[{"translation":"prendre","alternatives":["emporter"],"definition":"to get something with your hands, or to carry it with you","explanation":"Indique qu'on saisit un objet ou qu'on l'emporte ailleurs.","usage":"take + nom. Pour préciser la destination : take + nom + to + lieu.","grammar":"Passé : took. Participe passé : taken.","mistakes":"« Bring » signifie apporter vers la personne qui parle ; « take », emporter ailleurs.","regions":[],"examples":[{"en":"Take your umbrella.","fr":"Prends ton parapluie."}],"associations":[{"kind":"collocation","en":"take a photo","fr":"prendre une photo"},{"kind":"collocation","en":"take the bus","fr":"prendre le bus"}]},{"translation":"prendre (du temps)","alternatives":[],"definition":"to need an amount of time","explanation":"Sert à dire combien de temps dure une action ou un trajet.","usage":"It takes + durée + to + verbe.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"It takes twenty minutes to walk there.","fr":"Il faut vingt minutes pour y aller à pied."}],"associations":[{"kind":"collocation","en":"take a long time","fr":"prendre longtemps"}]}],"learning_rank":64},
{"lemma":"never","class":"adverb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈnevə","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈnevər","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":132,"per_million":812.83},{"source":"ngsl-spoken","rank":136,"per_million":660.35}],"senses":[{"translation":"jamais","alternatives":["ne ... jamais"],"definition":"not at any time","explanation":"Indique qu'une action n'arrive à aucun moment.","usage":"Avant le verbe, mais après « be ».","grammar":null,"mistakes":"Le verbe reste affirmatif : I never smoke, et non « I don't never smoke ».","regions":[],"examples":[{"en":"I have never been to Japan.","fr":"Je ne suis jamais allé au Japon."}],"associations":[{"kind":"collocation","en":"never again","fr":"plus jamais"},{"kind":"antonym","en":"always","fr":"toujours"}]}],"learning_rank":65},
{"lemma":"say","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"seɪ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"seɪ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":135,"per_million":776.25},{"source":"ngsl-spoken","rank":32,"per_million":6023.85}],"senses":[{"translation":"dire","alternatives":[],"definition":"to speak words","explanation":"S'emploie pour rapporter des paroles, sans forcément préciser à qui l'on parle.","usage":"say + paroles, say + that + phrase, say + chose + to + personne.","grammar":"Passé et participe passé : said, prononcé /sed/.","mistakes":"On dit « He told me » ou « He said to me », pas « He said me ».","regions":[],"examples":[{"en":"She said she was tired.","fr":"Elle a dit qu'elle était fatiguée."}],"associations":[{"kind":"collocation","en":"say hello","fr":"dire bonjour"},{"kind":"collocation","en":"say sorry","fr":"s'excuser"}]}],"learning_rank":66},
{"lemma":"love","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"lʌv","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"lʌv","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":147,"per_million":660.69},{"source":"ngsl-spoken","rank":267,"per_million":400.43}],"senses":[{"translation":"aimer","alternatives":["adorer"],"definition":"to like someone or something very much","explanation":"Plus fort que « like ». S'emploie pour une personne, une chose ou une activité.","usage":"Love + nom, ou love + verbe en -ing.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"I love this song.","fr":"J'adore cette chanson."}],"associations":[{"kind":"collocation","en":"I'd love to","fr":"avec grand plaisir"},{"kind":"antonym","en":"hate","fr":"détester"}]}],"learning_rank":67},
{"lemma":"man","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"mæn","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"mæn","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":148,"per_million":660.69},{"source":"ngsl-spoken","rank":198,"per_million":670.02}],"senses":[{"translation":"homme","alternatives":[],"definition":"an adult male person","explanation":"Un homme adulte.","usage":"a man, the man.","grammar":"Pluriel irrégulier : men.","mistakes":null,"regions":[],"examples":[{"en":"The man in the blue shirt is my uncle.","fr":"L'homme à la chemise bleue est mon oncle."}],"associations":[{"kind":"collocation","en":"a young man","fr":"un jeune homme"},{"kind":"antonym","en":"woman","fr":"femme"}]}],"learning_rank":68},
{"lemma":"home","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"həʊm","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"hoʊm","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":149,"per_million":645.65},{"source":"ngsl-spoken","rank":173,"per_million":607.19}],"senses":[{"translation":"maison","alternatives":["foyer","chez-soi"],"definition":"the place where you live","explanation":"L'endroit où l'on vit, avec une idée affective.","usage":"at home : à la maison. Go home et come home s'emploient sans « to ».","grammar":null,"mistakes":"On dit « at home », pas « at the home ».","regions":[],"examples":[{"en":"I'm staying at home tonight.","fr":"Je reste à la maison ce soir."}],"associations":[{"kind":"collocation","en":"at home","fr":"à la maison"},{"kind":"collocation","en":"leave home","fr":"quitter la maison"}]}],"learning_rank":69},
{"lemma":"long","class":"adjective","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"lɒŋ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"lɔːŋ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":150,"per_million":645.65},{"source":"ngsl-spoken","rank":145,"per_million":739.85}],"senses":[{"translation":"long","alternatives":["longue"],"definition":"not short, in distance or in time","explanation":"S'emploie pour une distance, une taille ou une durée.","usage":"Avant le nom, ou après « be ».","grammar":"Comparatif : longer. Superlatif : the longest.","mistakes":"Une personne est « tall », pas « long ».","regions":[],"examples":[{"en":"It was a long day.","fr":"La journée a été longue."}],"associations":[{"kind":"collocation","en":"a long time","fr":"longtemps"},{"kind":"antonym","en":"short","fr":"court"}]}],"learning_rank":70},
{"lemma":"look","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"lʊk","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"lʊk","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":151,"per_million":645.65},{"source":"ngsl-spoken","rank":70,"per_million":1882.7}],"senses":[{"translation":"regarder","alternatives":[],"definition":"to turn your eyes to something to see it","explanation":"On dirige volontairement les yeux vers quelque chose.","usage":"Look + at + ce que l'on regarde.","grammar":null,"mistakes":"Il faut « at » avant le complément : Look at this photo, pas « look this photo ».","regions":[],"examples":[{"en":"Look at that bird!","fr":"Regarde cet oiseau !"}],"associations":[{"kind":"collocation","en":"have a look","fr":"jeter un coup d'œil"}]},{"translation":"avoir l'air","alternatives":["sembler"],"definition":"to seem, from what you can see","explanation":"Décrit l'impression que donne une personne ou une chose.","usage":"Look + adjectif. Avec un nom : look like + nom.","grammar":null,"mistakes":"Pas de « at » dans ce sens : You look tired.","regions":[],"examples":[{"en":"You look happy today.","fr":"Tu as l'air heureux aujourd'hui."}],"associations":[{"kind":"collocation","en":"look like","fr":"ressembler à"}]}],"learning_rank":71},
{"lemma":"use","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"juːz","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"juːz","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":153,"per_million":645.65},{"source":"ngsl-spoken","rank":82,"per_million":1349.49}],"senses":[{"translation":"utiliser","alternatives":["se servir de"],"definition":"to do something with an object or a tool","explanation":"S'emploie pour un objet, un outil, un service ou un mot.","usage":"Sujet + use + objet. Pour dire à quoi il sert : use + objet + to + verbe.","grammar":"Passé et participe passé : used.","mistakes":"Ne confonds pas avec « used to », qui parle d'une habitude passée.","regions":[],"examples":[{"en":"Can I use your phone?","fr":"Est-ce que je peux utiliser ton téléphone ?"}],"associations":[{"kind":"collocation","en":"easy to use","fr":"facile à utiliser"}]}],"learning_rank":72},
{"lemma":"come","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"kʌm","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"kʌm","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":161,"per_million":602.56},{"source":"ngsl-spoken","rank":60,"per_million":2542.3}],"senses":[{"translation":"venir","alternatives":["arriver"],"definition":"to move towards the person who is speaking","explanation":"Exprime un mouvement vers la personne qui parle ou vers celle à qui l'on parle.","usage":"come + to + lieu, ou come + with + personne. Pas de « to » devant home et here.","grammar":"Passé : came. Participe passé : come.","mistakes":"« Come from » indique l'origine : I come from France.","regions":[],"examples":[{"en":"Can you come to my party?","fr":"Peux-tu venir à ma fête ?"}],"associations":[{"kind":"collocation","en":"come from","fr":"venir de"},{"kind":"collocation","en":"come back","fr":"revenir"},{"kind":"collocation","en":"come in","fr":"entrer"}]}],"learning_rank":73},
{"lemma":"always","class":"adverb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈɔːlwɪz","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈɔːlˌweɪz","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":167,"per_million":575.44},{"source":"ngsl-spoken","rank":146,"per_million":601.38}],"senses":[{"translation":"toujours","alternatives":[],"definition":"every time, or all the time","explanation":"Indique qu'une action se répète à chaque fois.","usage":"Avant le verbe, mais après « be » : I always walk, I am always late.","grammar":null,"mistakes":"« Toujours » au sens de « encore » se dit « still » : He is still here.","regions":[],"examples":[{"en":"She always arrives early.","fr":"Elle arrive toujours en avance."}],"associations":[{"kind":"collocation","en":"as always","fr":"comme toujours"},{"kind":"antonym","en":"never","fr":"jamais"}]}],"learning_rank":74},
{"lemma":"find","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"faɪnd","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"faɪnd","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":169,"per_million":575.44},{"source":"ngsl-spoken","rank":124,"per_million":981.61}],"senses":[{"translation":"trouver","alternatives":[],"definition":"to discover something you are looking for, or by chance","explanation":"Le résultat de la recherche. L'action de chercher se dit « look for ».","usage":"find + nom, ou find + nom + adjectif pour un avis.","grammar":"Passé et participe passé : found.","mistakes":null,"regions":[],"examples":[{"en":"I can't find my wallet.","fr":"Je ne trouve pas mon portefeuille."}],"associations":[{"kind":"collocation","en":"find a job","fr":"trouver un travail"},{"kind":"collocation","en":"find it difficult","fr":"trouver cela difficile"}]}],"learning_rank":75},
{"lemma":"help","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"help","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"help","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":171,"per_million":562.34},{"source":"ngsl-spoken","rank":209,"per_million":634.21}],"senses":[{"translation":"aider","alternatives":[],"definition":"to make it easier for someone to do something","explanation":"Apporter son aide à quelqu'un.","usage":"help + personne + verbe, avec ou sans « to ».","grammar":"Can't help + verbe en -ing : ne pas pouvoir s'empêcher de.","mistakes":null,"regions":[],"examples":[{"en":"Can you help me find my keys?","fr":"Peux-tu m'aider à trouver mes clés ?"}],"associations":[{"kind":"collocation","en":"help someone do something","fr":"aider quelqu'un à faire quelque chose"}]}],"learning_rank":76},
{"lemma":"old","class":"adjective","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"əʊld","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"oʊld","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":174,"per_million":562.34},{"source":"ngsl-spoken","rank":171,"per_million":518.34}],"senses":[{"translation":"vieux","alternatives":["âgé","ancien"],"definition":"having lived or existed for a long time","explanation":"Parle de l'âge d'une personne ou d'une chose.","usage":"Avant le nom, ou après une durée pour dire l'âge : ten years old.","grammar":"Comparatif : older. Superlatif : the oldest.","mistakes":"On dit « I am 30 years old », pas « I have 30 years ».","regions":[],"examples":[{"en":"How old are you?","fr":"Quel âge as-tu ?"}],"associations":[{"kind":"collocation","en":"an old friend","fr":"un ami de longue date"},{"kind":"antonym","en":"young","fr":"jeune"},{"kind":"antonym","en":"new","fr":"neuf"}]}],"learning_rank":77},
{"lemma":"thing","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"θɪŋ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"θɪŋ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":184,"per_million":524.81},{"source":"ngsl-spoken","rank":55,"per_million":2508.68}],"senses":[{"translation":"chose","alternatives":[],"definition":"an object, an idea or an action that you do not name exactly","explanation":"Mot passe-partout, comme « chose » ou « truc ».","usage":"a thing, things to do.","grammar":"Pluriel : things.","mistakes":null,"regions":[],"examples":[{"en":"I have a lot of things to do.","fr":"J'ai beaucoup de choses à faire."}],"associations":[{"kind":"collocation","en":"the first thing","fr":"la première chose"},{"kind":"collocation","en":"the same thing","fr":"la même chose"}]}],"learning_rank":78},
{"lemma":"give","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"ɡɪv","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ɡɪv","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":185,"per_million":512.86},{"source":"ngsl-spoken","rank":93,"per_million":1282.8}],"senses":[{"translation":"donner","alternatives":["offrir"],"definition":"to let someone have something","explanation":"Transmettre une chose à quelqu'un.","usage":"give + personne + chose, ou give + chose + to + personne.","grammar":"Passé : gave. Participe passé : given.","mistakes":"Pas de « to » quand la personne vient en premier : Give me the key.","regions":[],"examples":[{"en":"She gave me a book.","fr":"Elle m'a donné un livre."}],"associations":[{"kind":"collocation","en":"give advice","fr":"donner des conseils"},{"kind":"collocation","en":"give someone a hand","fr":"donner un coup de main à quelqu'un"}]}],"learning_rank":79},
{"lemma":"house","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"haʊs","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"haʊs","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":186,"per_million":512.86},{"source":"ngsl-spoken","rank":176,"per_million":507.01}],"senses":[{"translation":"maison","alternatives":[],"definition":"a building where people live","explanation":"Le bâtiment. Le foyer, le « chez soi », se dit « home ».","usage":"in the house, at my house.","grammar":"Pluriel : houses.","mistakes":null,"regions":[],"examples":[{"en":"They bought a house near the sea.","fr":"Ils ont acheté une maison près de la mer."}],"associations":[{"kind":"collocation","en":"move house","fr":"déménager"}]}],"learning_rank":80},
{"lemma":"school","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"skuːl","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"skuːl","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":188,"per_million":512.86},{"source":"ngsl-spoken","rank":147,"per_million":653.44}],"senses":[{"translation":"école","alternatives":[],"definition":"a place where children go to learn","explanation":"Du primaire au lycée. Aux États-Unis, le mot peut aussi désigner l'université.","usage":"at school, go to school : sans « the » quand on y va comme élève.","grammar":"Pluriel : schools.","mistakes":null,"regions":[],"examples":[{"en":"The children are at school.","fr":"Les enfants sont à l'école."}],"associations":[{"kind":"collocation","en":"go to school","fr":"aller à l'école"},{"kind":"collocation","en":"primary school","fr":"école primaire"}]}],"learning_rank":81},
{"lemma":"again","class":"adverb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"əˈɡen","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"əˈɡen","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":189,"per_million":501.19},{"source":"ngsl-spoken","rank":134,"per_million":700.88}],"senses":[{"translation":"encore","alternatives":["de nouveau"],"definition":"one more time","explanation":"L'action se répète.","usage":"En général en fin de phrase.","grammar":null,"mistakes":"« Encore » pour une action qui continue se dit « still ».","regions":[],"examples":[{"en":"Can you say that again?","fr":"Peux-tu répéter ?"}],"associations":[{"kind":"collocation","en":"once again","fr":"une fois de plus"}]}],"learning_rank":82},
{"lemma":"big","class":"adjective","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"bɪɡ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"bɪɡ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":200,"per_million":467.74},{"source":"ngsl-spoken","rank":138,"per_million":828.24}],"senses":[{"translation":"grand","alternatives":["gros"],"definition":"large in size","explanation":"Parle de la taille ou de l'importance.","usage":"Avant le nom, ou après « be ». Moins formel que « large ».","grammar":"Comparatif : bigger. Superlatif : the biggest.","mistakes":"Pour la taille d'une personne, on emploie « tall ».","regions":[],"examples":[{"en":"They have a big garden.","fr":"Ils ont un grand jardin."}],"associations":[{"kind":"collocation","en":"a big problem","fr":"un gros problème"},{"kind":"antonym","en":"small","fr":"petit"}]}],"learning_rank":83},
{"lemma":"feel","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"fiːl","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"fiːl","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":201,"per_million":467.74},{"source":"ngsl-spoken","rank":139,"per_million":828.73}],"senses":[{"translation":"se sentir","alternatives":["ressentir"],"definition":"to have an emotion or a feeling in your body","explanation":"Décrit une émotion ou un état physique.","usage":"Feel + adjectif.","grammar":"Passé et participe passé : felt.","mistakes":"Pas de pronom comme en français : I feel good, pas « I feel me good ».","regions":[],"examples":[{"en":"I feel much better today.","fr":"Je me sens beaucoup mieux aujourd'hui."}],"associations":[{"kind":"collocation","en":"feel sick","fr":"avoir la nausée ; se sentir malade"}]}],"learning_rank":84},
{"lemma":"family","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈfæmli","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈfæməli","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":205,"per_million":457.09},{"source":"ngsl-spoken","rank":274,"per_million":479.38}],"senses":[{"translation":"famille","alternatives":[],"definition":"a group of people who are related to each other","explanation":"Les parents, les enfants et les proches.","usage":"Souvent avec un possessif : my family.","grammar":"Pluriel : families. En anglais britannique, le verbe peut être au pluriel : My family are here.","mistakes":null,"regions":[],"examples":[{"en":"My family lives in Lyon.","fr":"Ma famille vit à Lyon."}],"associations":[{"kind":"collocation","en":"a big family","fr":"une grande famille"}]}],"learning_rank":85},
{"lemma":"put","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"pʊt","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"pʊt","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":209,"per_million":457.09},{"source":"ngsl-spoken","rank":91,"per_million":1108.95}],"senses":[{"translation":"mettre","alternatives":["poser"],"definition":"to move something to a place","explanation":"On place un objet quelque part.","usage":"Put + objet + lieu. Le lieu est obligatoire.","grammar":"Passé et participe passé : put, sans changement.","mistakes":"Pour mettre un vêtement, on dit « put on ».","regions":[],"examples":[{"en":"Put the bags on the table.","fr":"Pose les sacs sur la table."}],"associations":[{"kind":"collocation","en":"put on a coat","fr":"mettre un manteau"}]}],"learning_rank":86},
{"lemma":"money","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈmʌni","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈmʌni","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":210,"per_million":436.52},{"source":"ngsl-spoken","rank":167,"per_million":646.72}],"senses":[{"translation":"argent","alternatives":[],"definition":"the coins and notes that you use to buy things","explanation":"L'argent qui sert à payer. Le métal se dit « silver ».","usage":"some money, a lot of money.","grammar":"Indénombrable : how much money, et non « how many moneys ».","mistakes":"Le verbe est au singulier : The money is on the table.","regions":[],"examples":[{"en":"I don't have enough money.","fr":"Je n'ai pas assez d'argent."}],"associations":[{"kind":"collocation","en":"save money","fr":"économiser"},{"kind":"collocation","en":"spend money","fr":"dépenser de l'argent"},{"kind":"collocation","en":"earn money","fr":"gagner de l'argent"}]}],"learning_rank":87},
{"lemma":"free","class":"adjective","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"friː","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"friː","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":211,"per_million":426.58},{"source":"ngsl-spoken","rank":554,"per_million":167.55}],"senses":[{"translation":"libre","alternatives":[],"definition":"not busy, or able to do what you want","explanation":"Qui n'est pas occupé, ou qui n'est pas limité.","usage":"Après « be » pour une disponibilité : Are you free tonight?","grammar":"Comparatif : freer.","mistakes":null,"regions":[],"examples":[{"en":"Are you free on Saturday?","fr":"Es-tu libre samedi ?"}],"associations":[{"kind":"collocation","en":"free time","fr":"temps libre"}]},{"translation":"gratuit","alternatives":[],"definition":"costing no money","explanation":"Qui ne coûte rien.","usage":"Avant le nom, ou après « be ».","grammar":null,"mistakes":"Un seul mot anglais pour « libre » et « gratuit » : le contexte fait la différence.","regions":[],"examples":[{"en":"The museum is free on Sundays.","fr":"Le musée est gratuit le dimanche."}],"associations":[{"kind":"collocation","en":"free of charge","fr":"gratuitement"}]}],"learning_rank":88},
{"lemma":"city","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈsɪti","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈsɪti","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":217,"per_million":407.38},{"source":"ngsl-spoken","rank":540,"per_million":311.82}],"senses":[{"translation":"ville","alternatives":["grande ville"],"definition":"a large town","explanation":"Une ville importante. Une petite ville se dit « town ».","usage":"in the city, the city centre.","grammar":"Pluriel : cities.","mistakes":null,"regions":[],"examples":[{"en":"Sydney is the largest city in Australia.","fr":"Sydney est la plus grande ville d'Australie."}],"associations":[{"kind":"collocation","en":"city centre","fr":"centre-ville"}]}],"learning_rank":89},
{"lemma":"name","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"neɪm","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"neɪm","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":220,"per_million":407.38},{"source":"ngsl-spoken","rank":223,"per_million":427.54}],"senses":[{"translation":"nom","alternatives":[],"definition":"the word that a person or thing is called by","explanation":"Le nom d'une personne ou d'une chose. First name : prénom. Surname ou last name : nom de famille.","usage":"My name is + nom.","grammar":"Pluriel : names.","mistakes":null,"regions":[],"examples":[{"en":"What's your name?","fr":"Comment t'appelles-tu ?"}],"associations":[{"kind":"collocation","en":"first name","fr":"prénom"},{"kind":"collocation","en":"last name","fr":"nom de famille"}]}],"learning_rank":90},
{"lemma":"night","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"naɪt","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"naɪt","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":221,"per_million":407.38},{"source":"ngsl-spoken","rank":199,"per_million":430.25}],"senses":[{"translation":"nuit","alternatives":["soir"],"definition":"the time when it is dark and most people sleep","explanation":"Couvre la nuit et souvent la fin de la soirée.","usage":"At night : la nuit. Last night : hier soir, ou la nuit dernière.","grammar":null,"mistakes":"« Good night » se dit en partant se coucher, pas pour saluer en arrivant.","regions":[],"examples":[{"en":"It's cold at night.","fr":"Il fait froid la nuit."}],"associations":[{"kind":"collocation","en":"last night","fr":"hier soir ; la nuit dernière"}]}],"learning_rank":91},
{"lemma":"play","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"pleɪ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"pleɪ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":222,"per_million":407.38},{"source":"ngsl-spoken","rank":194,"per_million":636.68}],"senses":[{"translation":"jouer","alternatives":[],"definition":"to do a game or a sport, or to have fun","explanation":"S'emploie pour les jeux, les sports de balle et les enfants qui s'amusent.","usage":"Play + sport ou jeu, sans article.","grammar":null,"mistakes":"On dit « play football », pas « play at football ».","regions":[],"examples":[{"en":"The children are playing outside.","fr":"Les enfants jouent dehors."}],"associations":[{"kind":"collocation","en":"play football","fr":"jouer au football"}]},{"translation":"jouer de","alternatives":[],"definition":"to make music with an instrument","explanation":"S'emploie avec un instrument de musique.","usage":"Play + the + instrument.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"My sister plays the piano.","fr":"Ma sœur joue du piano."}],"associations":[{"kind":"collocation","en":"play the guitar","fr":"jouer de la guitare"}]}],"learning_rank":92},
{"lemma":"start","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"stɑːt","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"stɑːrt","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":248,"per_million":363.08},{"source":"ngsl-spoken","rank":121,"per_million":863.3}],"senses":[{"translation":"commencer","alternatives":["démarrer"],"definition":"to begin to do something, or to begin to happen","explanation":"Marque le début d'une action ou d'un événement.","usage":"Start + nom, start + to + verbe, ou start + verbe en -ing.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"The class starts at nine.","fr":"Le cours commence à neuf heures."}],"associations":[{"kind":"collocation","en":"start work","fr":"commencer le travail"},{"kind":"synonym","en":"begin","fr":"commencer"}]}],"learning_rank":93},
{"lemma":"week","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"wiːk","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"wiːk","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":251,"per_million":363.08},{"source":"ngsl-spoken","rank":132,"per_million":794.17}],"senses":[{"translation":"semaine","alternatives":[],"definition":"a period of seven days","explanation":"Les sept jours du calendrier.","usage":"Sans préposition avec this, last et next : I start next week.","grammar":"Pluriel : weeks. « Twice a week » : deux fois par semaine.","mistakes":"On dit « next week », pas « the next week », pour parler de la semaine prochaine.","regions":[],"examples":[{"en":"I work five days a week.","fr":"Je travaille cinq jours par semaine."}],"associations":[{"kind":"collocation","en":"next week","fr":"la semaine prochaine"},{"kind":"collocation","en":"last week","fr":"la semaine dernière"}]}],"learning_rank":94},
{"lemma":"person","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈpɜːsən","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈpɜːrsən","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":257,"per_million":354.81},{"source":"ngsl-spoken","rank":287,"per_million":360.43}],"senses":[{"translation":"personne","alternatives":[],"definition":"a man, woman or child","explanation":"Un être humain, quel que soit son âge ou son sexe.","usage":"Au singulier surtout. Au pluriel, on emploie « people ».","grammar":null,"mistakes":"« Persons » existe, mais se limite à des textes officiels.","regions":[],"examples":[{"en":"She's a very kind person.","fr":"C'est une personne très gentille."}],"associations":[{"kind":"collocation","en":"the right person","fr":"la bonne personne"}]}],"learning_rank":95},
{"lemma":"today","class":"adverb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"təˈdeɪ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"təˈdeɪ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":258,"per_million":354.81},{"source":"ngsl-spoken","rank":187,"per_million":943.02}],"senses":[{"translation":"aujourd'hui","alternatives":[],"definition":"on this day","explanation":"Le jour où l'on parle.","usage":"En début ou en fin de phrase, sans préposition.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"I'm not working today.","fr":"Je ne travaille pas aujourd'hui."}],"associations":[{"kind":"collocation","en":"later today","fr":"plus tard dans la journée"}]}],"learning_rank":96},
{"lemma":"live","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"lɪv","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"lɪv","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":263,"per_million":346.74},{"source":"ngsl-spoken","rank":178,"per_million":611.69}],"senses":[{"translation":"habiter","alternatives":["vivre"],"definition":"to have your home in a place","explanation":"Sert à dire où l'on habite, ou simplement qu'on est en vie.","usage":"live + in + ville ou pays ; live + at + adresse ; live + with + personne.","grammar":null,"mistakes":"Ne confonds pas avec « leave » (partir), dont le « i » est long.","regions":[],"examples":[{"en":"I live in Perth.","fr":"J'habite à Perth."}],"associations":[{"kind":"collocation","en":"live alone","fr":"vivre seul"},{"kind":"collocation","en":"live abroad","fr":"vivre à l'étranger"}]}],"learning_rank":97},
{"lemma":"read","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"riːd","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"riːd","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":266,"per_million":346.74},{"source":"ngsl-spoken","rank":153,"per_million":509.62}],"senses":[{"translation":"lire","alternatives":[],"definition":"to look at words and understand them","explanation":"S'emploie pour un livre, un message, un panneau, etc.","usage":"Read + texte. Read to + personne : lire à quelqu'un.","grammar":"Passé et participe passé : read, écrits pareil mais prononcés comme la couleur « red ».","mistakes":null,"regions":[],"examples":[{"en":"She reads a book every month.","fr":"Elle lit un livre chaque mois."}],"associations":[{"kind":"collocation","en":"read a book","fr":"lire un livre"}]}],"learning_rank":98},
{"lemma":"bad","class":"adjective","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"bæd","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"bæd","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":270,"per_million":338.84},{"source":"ngsl-spoken","rank":206,"per_million":464.99}],"senses":[{"translation":"mauvais","alternatives":[],"definition":"not good, or not nice","explanation":"Qualifie ce qui est de mauvaise qualité, désagréable ou grave.","usage":"Avant le nom, ou après « be ».","grammar":"Comparatif : worse. Superlatif : the worst.","mistakes":"« Badder » n'est pas correct.","regions":[],"examples":[{"en":"We had bad weather all week.","fr":"Nous avons eu du mauvais temps toute la semaine."}],"associations":[{"kind":"collocation","en":"bad news","fr":"une mauvaise nouvelle"},{"kind":"collocation","en":"bad at something","fr":"mauvais en quelque chose"},{"kind":"antonym","en":"good","fr":"bon"}]}],"learning_rank":99},
{"lemma":"tell","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"tel","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"tel","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":277,"per_million":338.84},{"source":"ngsl-spoken","rank":101,"per_million":1174.38}],"senses":[{"translation":"dire (à quelqu'un)","alternatives":["raconter"],"definition":"to give information to someone by speaking or writing","explanation":"On précise presque toujours à qui l'on parle.","usage":"tell + personne + information.","grammar":"Passé et participe passé : told. Pour un ordre : tell + personne + to + verbe.","mistakes":"Pas de « to » devant la personne : Tell me, et non « Tell to me ».","regions":[],"examples":[{"en":"Tell me about your holiday.","fr":"Raconte-moi tes vacances."}],"associations":[{"kind":"collocation","en":"tell the truth","fr":"dire la vérité"},{"kind":"collocation","en":"tell a story","fr":"raconter une histoire"}]}],"learning_rank":100},
{"lemma":"water","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈwɔːtə","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈwɔːtər","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":284,"per_million":331.13},{"source":"ngsl-spoken","rank":346,"per_million":260.93}],"senses":[{"translation":"eau","alternatives":[],"definition":"the clear liquid that falls as rain and that we drink","explanation":"L'eau, au robinet, en bouteille ou dans la mer.","usage":"some water, a glass of water.","grammar":"Indénombrable : pas de « a water », sauf en commandant (a bottle of water est plus sûr).","mistakes":null,"regions":[],"examples":[{"en":"Could I have a glass of water, please?","fr":"Pourrais-je avoir un verre d'eau, s'il vous plaît ?"}],"associations":[{"kind":"collocation","en":"a bottle of water","fr":"une bouteille d'eau"},{"kind":"collocation","en":"tap water","fr":"eau du robinet"}]}],"learning_rank":101},
{"lemma":"head","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"hed","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"hed","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":288,"per_million":323.59},{"source":"ngsl-spoken","rank":378,"per_million":298.15}],"senses":[{"translation":"tête","alternatives":[],"definition":"the top part of your body, with your eyes, nose and mouth","explanation":"La partie du corps au-dessus du cou.","usage":"Avec un possessif : my head, his head.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"He has a hat on his head.","fr":"Il a un chapeau sur la tête."}],"associations":[{"kind":"collocation","en":"shake your head","fr":"faire non de la tête"}]}],"learning_rank":102},
{"lemma":"small","class":"adjective","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"smɔːl","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"smɔːl","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":291,"per_million":323.59},{"source":"ngsl-spoken","rank":322,"per_million":309.71}],"senses":[{"translation":"petit","alternatives":[],"definition":"not large in size or amount","explanation":"Parle de la taille ou de la quantité, de façon neutre.","usage":"Avant le nom, ou après « be ».","grammar":"Comparatif : smaller. Superlatif : the smallest.","mistakes":"Pour la taille d'une personne, on emploie « short ».","regions":[],"examples":[{"en":"I live in a small flat.","fr":"J'habite dans un petit appartement."}],"associations":[{"kind":"collocation","en":"a small town","fr":"une petite ville"},{"kind":"antonym","en":"big","fr":"grand"}]}],"learning_rank":103},
{"lemma":"job","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"dʒəʊb","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"dʒɑːb","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":296,"per_million":316.23},{"source":"ngsl-spoken","rank":196,"per_million":520.39}],"senses":[{"translation":"emploi","alternatives":["travail"],"definition":"the work you do regularly to earn money","explanation":"Un poste précis, qu'on peut compter, contrairement à « work ».","usage":"a job as + a + métier : a job as a cook.","grammar":"Pluriel : jobs.","mistakes":null,"regions":[],"examples":[{"en":"He is looking for a job.","fr":"Il cherche un emploi."}],"associations":[{"kind":"collocation","en":"a part-time job","fr":"un emploi à temps partiel"},{"kind":"collocation","en":"Good job!","fr":"bon travail !"}]}],"learning_rank":104},
{"lemma":"run","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"rʌn","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"rʌn","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":309,"per_million":309.03},{"source":"ngsl-spoken","rank":224,"per_million":538.65}],"senses":[{"translation":"courir","alternatives":[],"definition":"to move very fast on your feet","explanation":"Se déplacer à pied plus vite qu'en marchant.","usage":"Run seul, ou run + direction.","grammar":"Passé : ran. Participe passé : run. En -ing : running, avec deux n.","mistakes":null,"regions":[],"examples":[{"en":"I run in the park on Sundays.","fr":"Je cours au parc le dimanche."}],"associations":[{"kind":"collocation","en":"run fast","fr":"courir vite"}]}],"learning_rank":105},
{"lemma":"open","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈəʊpən","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈoʊpən","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":314,"per_million":302},{"source":"ngsl-spoken","rank":288,"per_million":349.14}],"senses":[{"translation":"ouvrir","alternatives":[],"definition":"to move something so that it is not closed","explanation":"S'emploie pour une porte, un livre, une boîte ou un magasin.","usage":"Open + objet, ou sujet + open pour un magasin.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"Can you open the window, please?","fr":"Peux-tu ouvrir la fenêtre, s'il te plaît ?"}],"associations":[{"kind":"collocation","en":"open the door","fr":"ouvrir la porte"},{"kind":"antonym","en":"close","fr":"fermer"}]}],"learning_rank":106},
{"lemma":"car","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"kɑː","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"kɑːr","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":334,"per_million":281.84},{"source":"ngsl-spoken","rank":219,"per_million":346.14}],"senses":[{"translation":"voiture","alternatives":[],"definition":"a road vehicle with four wheels and an engine","explanation":"Un véhicule pour quelques personnes.","usage":"by car : en voiture, sans article.","grammar":"Pluriel : cars.","mistakes":null,"regions":[],"examples":[{"en":"We went there by car.","fr":"Nous y sommes allés en voiture."}],"associations":[{"kind":"collocation","en":"drive a car","fr":"conduire une voiture"},{"kind":"collocation","en":"car park","fr":"parking"}]}],"learning_rank":107},
{"lemma":"important","class":"adjective","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ɪmˈpɔːtənt","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˌɪmˈpɔːrtənt","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":347,"per_million":275.42},{"source":"ngsl-spoken","rank":243,"per_million":461.83}],"senses":[{"translation":"important","alternatives":[],"definition":"having a big effect or great value","explanation":"Même sens qu'en français.","usage":"important + to + verbe ; important + for + personne.","grammar":"Comparatif : more important. Superlatif : the most important.","mistakes":"Pour une grande quantité, on dit « large » : a large sum of money.","regions":[],"examples":[{"en":"Sleep is important for your health.","fr":"Le sommeil est important pour la santé."}],"associations":[{"kind":"collocation","en":"an important meeting","fr":"une réunion importante"}]}],"learning_rank":108},
{"lemma":"book","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"bʊk","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"bʊk","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":353,"per_million":269.15},{"source":"ngsl-spoken","rank":222,"per_million":545.65}],"senses":[{"translation":"livre","alternatives":[],"definition":"pages with words or pictures that you read","explanation":"S'emploie pour un livre papier ou numérique.","usage":"A book about + sujet, a book by + auteur.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"This is a good book.","fr":"C'est un bon livre."}],"associations":[{"kind":"collocation","en":"read a book","fr":"lire un livre"}]}],"learning_rank":109},
{"lemma":"young","class":"adjective","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"jʌŋ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"jʌŋ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":364,"per_million":269.15},{"source":"ngsl-spoken","rank":366,"per_million":347.45}],"senses":[{"translation":"jeune","alternatives":[],"definition":"not old","explanation":"S'emploie pour les personnes et les animaux.","usage":"Avant le nom, ou après « be ».","grammar":"Comparatif : younger. Superlatif : the youngest.","mistakes":"« Les jeunes » se dit « young people ».","regions":[],"examples":[{"en":"She is younger than me.","fr":"Elle est plus jeune que moi."}],"associations":[{"kind":"collocation","en":"young people","fr":"les jeunes"},{"kind":"antonym","en":"old","fr":"vieux"}]}],"learning_rank":110},
{"lemma":"talk","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"tɔːk","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"tɔːk","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":368,"per_million":263.03},{"source":"ngsl-spoken","rank":99,"per_million":1647.55}],"senses":[{"translation":"parler","alternatives":["discuter"],"definition":"to say things to someone in a conversation","explanation":"Met l'accent sur l'échange entre des personnes.","usage":"Talk to + personne, talk about + sujet.","grammar":null,"mistakes":"Pour une langue, on emploie « speak » : I speak English.","regions":[],"examples":[{"en":"We need to talk about money.","fr":"Il faut que nous parlions d'argent."}],"associations":[{"kind":"collocation","en":"talk to a friend","fr":"parler à un ami"}]}],"learning_rank":111},
{"lemma":"hand","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"hænd","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"hænd","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":375,"per_million":257.04},{"source":"ngsl-spoken","rank":293,"per_million":322.12}],"senses":[{"translation":"main","alternatives":[],"definition":"the part of your body at the end of your arm","explanation":"La partie du corps qui sert à tenir les objets.","usage":"En anglais, on précise à qui elle est : my hand, your hands.","grammar":null,"mistakes":"On dit « Wash your hands », pas « Wash the hands ».","regions":[],"examples":[{"en":"Hold my hand.","fr":"Tiens-moi la main."}],"associations":[{"kind":"collocation","en":"right hand","fr":"main droite"}]}],"learning_rank":112},
{"lemma":"often","class":"adverb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈɒfən","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈɔːfən","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":379,"per_million":257.04},{"source":"ngsl-spoken","rank":469,"per_million":209.56}],"senses":[{"translation":"souvent","alternatives":[],"definition":"many times","explanation":"Indique une fréquence élevée.","usage":"Avant le verbe principal, mais après « be ».","grammar":null,"mistakes":"On dit « I often go », pas « I go often there ».","regions":[],"examples":[{"en":"I often cook at home.","fr":"Je cuisine souvent à la maison."}],"associations":[{"kind":"collocation","en":"how often","fr":"combien de fois ; à quelle fréquence"}]}],"learning_rank":113},
{"lemma":"food","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"fuːd","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"fuːd","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":386,"per_million":251.19},{"source":"ngsl-spoken","rank":500,"per_million":206.11}],"senses":[{"translation":"nourriture","alternatives":["cuisine"],"definition":"things that people or animals eat","explanation":"Tout ce qui se mange, ou la cuisine d'un pays.","usage":"some food, Italian food.","grammar":"Indénombrable le plus souvent.","mistakes":null,"regions":[],"examples":[{"en":"I love Thai food.","fr":"J'adore la cuisine thaïlandaise."}],"associations":[{"kind":"collocation","en":"fast food","fr":"restauration rapide"},{"kind":"collocation","en":"healthy food","fr":"nourriture saine"}]}],"learning_rank":114},
{"lemma":"pay","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"peɪ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"peɪ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":390,"per_million":251.19},{"source":"ngsl-spoken","rank":166,"per_million":526.26}],"senses":[{"translation":"payer","alternatives":[],"definition":"to give money for something","explanation":"Donner de l'argent en échange d'un produit, d'un service ou d'un travail.","usage":"pay + for + chose achetée ; pay + personne ou facture.","grammar":"Passé et participe passé : paid.","mistakes":"On dit « pay for the meal », pas « pay the meal ».","regions":[],"examples":[{"en":"Can I pay by card?","fr":"Est-ce que je peux payer par carte ?"}],"associations":[{"kind":"collocation","en":"pay by card","fr":"payer par carte"},{"kind":"collocation","en":"pay the bill","fr":"payer l'addition"}]}],"learning_rank":115},
{"lemma":"room","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ruːm","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ruːm","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":403,"per_million":245.47},{"source":"ngsl-spoken","rank":301,"per_million":231.98}],"senses":[{"translation":"pièce","alternatives":["chambre"],"definition":"a part of a building with its own walls and door","explanation":"Mot général. Le contexte ou un autre mot précise l'usage : bedroom, bathroom.","usage":"In + the + room.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"There are four rooms in the house.","fr":"Il y a quatre pièces dans la maison."}],"associations":[{"kind":"collocation","en":"hotel room","fr":"chambre d'hôtel"}]},{"translation":"place","alternatives":[],"definition":"enough space for something","explanation":"L'espace disponible.","usage":"Room for + nom. Sans article ni pluriel dans ce sens.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"There's no room for the sofa.","fr":"Il n'y a pas de place pour le canapé."}],"associations":[{"kind":"collocation","en":"make room","fr":"faire de la place"}]}],"learning_rank":116},
{"lemma":"friend","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"frend","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"frend","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":420,"per_million":234.42},{"source":"ngsl-spoken","rank":272,"per_million":321.42}],"senses":[{"translation":"ami","alternatives":["amie"],"definition":"a person you know well and like","explanation":"Le mot est le même au masculin et au féminin.","usage":"a friend of mine : un de mes amis.","grammar":"Pluriel : friends. Make friends : se faire des amis.","mistakes":null,"regions":[],"examples":[{"en":"She's my best friend.","fr":"C'est ma meilleure amie."}],"associations":[{"kind":"collocation","en":"best friend","fr":"meilleur ami"},{"kind":"collocation","en":"make friends","fr":"se faire des amis"}]}],"learning_rank":117},
{"lemma":"close","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"kləʊz","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"kloʊz","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":431,"per_million":229.09},{"source":"ngsl-spoken","rank":324,"per_million":379.41}],"senses":[{"translation":"fermer","alternatives":[],"definition":"to move something so that it is not open","explanation":"S'emploie pour une porte, les yeux, un livre ou un magasin.","usage":"Close + objet, ou sujet + close pour un magasin.","grammar":null,"mistakes":"Le verbe finit par le son z. L'adjectif « close » (proche) finit par le son s.","regions":[],"examples":[{"en":"The shop closes at five.","fr":"Le magasin ferme à cinq heures."}],"associations":[{"kind":"collocation","en":"close your eyes","fr":"fermer les yeux"},{"kind":"antonym","en":"open","fr":"ouvrir"}]}],"learning_rank":118},
{"lemma":"happy","class":"adjective","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈhæpi","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈhæpi","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":443,"per_million":223.87},{"source":"ngsl-spoken","rank":434,"per_million":169.73}],"senses":[{"translation":"heureux","alternatives":["content"],"definition":"feeling pleased and good","explanation":"Exprime la joie ou la satisfaction.","usage":"happy + about ou with + chose ; happy + to + verbe.","grammar":"Comparatif : happier. Superlatif : the happiest.","mistakes":null,"regions":[],"examples":[{"en":"I'm happy to see you.","fr":"Je suis content de te voir."}],"associations":[{"kind":"collocation","en":"Happy birthday!","fr":"Joyeux anniversaire !"},{"kind":"antonym","en":"sad","fr":"triste"}]}],"learning_rank":119},
{"lemma":"question","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈkwestʃən","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈkwestʃən","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":448,"per_million":223.87},{"source":"ngsl-spoken","rank":141,"per_million":861.46}],"senses":[{"translation":"question","alternatives":[],"definition":"a sentence that asks for information","explanation":"Même mot et même sens qu'en français, avec une prononciation différente.","usage":"ask a question ; a question about + sujet.","grammar":"Pluriel : questions.","mistakes":"On dit « ask a question », pas « make a question ».","regions":[],"examples":[{"en":"Does anyone have a question?","fr":"Est-ce que quelqu'un a une question ?"}],"associations":[{"kind":"collocation","en":"answer a question","fr":"répondre à une question"}]}],"learning_rank":120},
{"lemma":"wait","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"weɪt","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"weɪt","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":451,"per_million":223.87},{"source":"ngsl-spoken","rank":285,"per_million":266.83}],"senses":[{"translation":"attendre","alternatives":[],"definition":"to stay in a place until something happens","explanation":"Rester sur place ou patienter jusqu'à un événement.","usage":"wait + for + personne ou chose.","grammar":null,"mistakes":"Le « for » est obligatoire : I'm waiting for you, et non « I'm waiting you ».","regions":[],"examples":[{"en":"Wait for me!","fr":"Attends-moi !"}],"associations":[{"kind":"collocation","en":"wait a minute","fr":"attends une minute"},{"kind":"collocation","en":"wait for the bus","fr":"attendre le bus"}]}],"learning_rank":121},
{"lemma":"woman","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈwʊmən","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈwʊmən","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":452,"per_million":223.87},{"source":"ngsl-spoken","rank":262,"per_million":571.57}],"senses":[{"translation":"femme","alternatives":[],"definition":"an adult female person","explanation":"Une femme adulte. L'épouse se dit « wife ».","usage":"a woman, the woman.","grammar":"Pluriel irrégulier : women, prononcé /ˈwɪmɪn/.","mistakes":null,"regions":[],"examples":[{"en":"That woman is my teacher.","fr":"Cette femme est ma professeure."}],"associations":[{"kind":"collocation","en":"a young woman","fr":"une jeune femme"},{"kind":"antonym","en":"man","fr":"homme"}]}],"learning_rank":122},
{"lemma":"ask","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ɑːsk","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"æsk","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":453,"per_million":218.78},{"source":"ngsl-spoken","rank":140,"per_million":754.37}],"senses":[{"translation":"demander","alternatives":["poser une question"],"definition":"to say something to get information or help","explanation":"Sert à poser une question ou à demander un service.","usage":"ask + personne ; ask + for + chose voulue ; ask + personne + to + verbe.","grammar":null,"mistakes":"« Poser une question » se dit « ask a question », sans « for ».","regions":[],"examples":[{"en":"Can I ask you a question?","fr":"Est-ce que je peux te poser une question ?"}],"associations":[{"kind":"collocation","en":"ask a question","fr":"poser une question"},{"kind":"collocation","en":"ask for help","fr":"demander de l'aide"}]}],"learning_rank":123},
{"lemma":"late","class":"adjective","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"leɪt","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"leɪt","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":456,"per_million":218.78},{"source":"ngsl-spoken","rank":244,"per_million":511.67}],"senses":[{"translation":"en retard","alternatives":["tardif"],"definition":"after the right or usual time","explanation":"Pour une personne en retard, ou une heure avancée.","usage":"Be late for + événement.","grammar":null,"mistakes":"« Lately » veut dire « récemment », pas « en retard ».","regions":[],"examples":[{"en":"Sorry, I'm late.","fr":"Désolé, je suis en retard."}],"associations":[{"kind":"collocation","en":"be late for work","fr":"être en retard au travail"},{"kind":"antonym","en":"early","fr":"en avance"}]}],"learning_rank":124},
{"lemma":"leave","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"liːv","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"liːv","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":457,"per_million":218.78},{"source":"ngsl-spoken","rank":155,"per_million":602.06}],"senses":[{"translation":"partir","alternatives":["quitter"],"definition":"to go away from a place or a person","explanation":"Indique le départ, avec ou sans le lieu que l'on quitte.","usage":"Leave seul, ou leave + lieu. Pour la destination : leave for + lieu.","grammar":"Passé et participe passé : left.","mistakes":"On dit « leave the house », pas « leave from the house ».","regions":[],"examples":[{"en":"The train leaves at six.","fr":"Le train part à six heures."}],"associations":[{"kind":"collocation","en":"leave work","fr":"quitter le travail"}]},{"translation":"laisser","alternatives":["oublier quelque part"],"definition":"to not take something with you","explanation":"Un objet reste à un endroit, exprès ou par oubli.","usage":"Leave + objet + lieu.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"I left my keys at home.","fr":"J'ai laissé mes clés à la maison."}],"associations":[{"kind":"collocation","en":"leave a message","fr":"laisser un message"}]}],"learning_rank":125},
{"lemma":"watch","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"wɒtʃ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"wɑːtʃ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":461,"per_million":218.78},{"source":"ngsl-spoken","rank":275,"per_million":319.82}],"senses":[{"translation":"regarder","alternatives":[],"definition":"to look at something for some time","explanation":"S'emploie pour ce qui bouge ou dure : un film, un match, des enfants qui jouent.","usage":"Watch + nom, sans préposition.","grammar":"He watches, avec -es.","mistakes":"Pour une photo ou un objet immobile, on emploie « look at ».","regions":[],"examples":[{"en":"We watch TV in the evening.","fr":"Nous regardons la télé le soir."}],"associations":[{"kind":"collocation","en":"watch a film","fr":"regarder un film"}]}],"learning_rank":126},
{"lemma":"morning","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈmɔːnɪŋ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈmɔːrnɪŋ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":470,"per_million":213.8},{"source":"ngsl-spoken","rank":228,"per_million":318.59}],"senses":[{"translation":"matin","alternatives":["matinée"],"definition":"the early part of the day, before 12 o'clock","explanation":"Du lever du soleil à midi.","usage":"In the morning : le matin. On + jour + morning : lundi matin, etc.","grammar":null,"mistakes":"On dit « this morning », sans « in ».","regions":[],"examples":[{"en":"I drink coffee in the morning.","fr":"Je bois du café le matin."}],"associations":[{"kind":"collocation","en":"good morning","fr":"bonjour"}]}],"learning_rank":127},
{"lemma":"stay","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"steɪ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"steɪ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":473,"per_million":213.8},{"source":"ngsl-spoken","rank":304,"per_million":306.33}],"senses":[{"translation":"rester","alternatives":[],"definition":"to not leave a place","explanation":"On ne quitte pas un lieu.","usage":"Stay + lieu.","grammar":null,"mistakes":"« Stay » parle d'un lieu, pas d'une quantité : « Il reste deux pommes » se dit « There are two apples left ».","regions":[],"examples":[{"en":"I'm staying at home tonight.","fr":"Je reste à la maison ce soir."}],"associations":[{"kind":"collocation","en":"stay in bed","fr":"rester au lit"}]},{"translation":"loger","alternatives":["séjourner"],"definition":"to live in a place for a short time, as a visitor","explanation":"Pour un hôtel ou un séjour chez quelqu'un.","usage":"Stay at + hôtel, stay with + personne.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"We stayed at a small hotel.","fr":"Nous avons logé dans un petit hôtel."}],"associations":[{"kind":"collocation","en":"stay with friends","fr":"loger chez des amis"}]}],"learning_rank":128},
{"lemma":"buy","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"baɪ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"baɪ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":476,"per_million":208.93},{"source":"ngsl-spoken","rank":192,"per_million":385.9}],"senses":[{"translation":"acheter","alternatives":[],"definition":"to get something by paying money for it","explanation":"Obtenir une chose en échange d'argent.","usage":"buy + chose ; buy + personne + chose.","grammar":"Passé et participe passé : bought.","mistakes":null,"regions":[],"examples":[{"en":"I need to buy some bread.","fr":"Je dois acheter du pain."}],"associations":[{"kind":"collocation","en":"buy a ticket","fr":"acheter un billet"},{"kind":"collocation","en":"buy something online","fr":"acheter quelque chose en ligne"},{"kind":"antonym","en":"sell","fr":"vendre"}]}],"learning_rank":129},
{"lemma":"child","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"tʃaɪld","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"tʃaɪld","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":500,"per_million":199.53},{"source":"ngsl-spoken","rank":191,"per_million":589.79}],"senses":[{"translation":"enfant","alternatives":[],"definition":"a young person who is not yet an adult","explanation":"Un jeune être humain, ou le fils ou la fille de quelqu'un. À l'oral, on dit souvent « kid ».","usage":"a child, an only child.","grammar":"Pluriel irrégulier : children.","mistakes":"« Childrens » n'existe pas.","regions":[],"examples":[{"en":"They have one child.","fr":"Ils ont un enfant."}],"associations":[{"kind":"collocation","en":"an only child","fr":"un enfant unique"},{"kind":"synonym","en":"kid","fr":"gamin, enfant"}]}],"learning_rank":130},
{"lemma":"phone","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"fəʊn","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"foʊn","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":506,"per_million":199.53},{"source":"ngsl-spoken","rank":325,"per_million":247.29}],"senses":[{"translation":"téléphone","alternatives":[],"definition":"a thing you use to speak to someone who is far away","explanation":"Forme courte et courante de « telephone ». Désigne souvent un portable.","usage":"On the phone : au téléphone.","grammar":null,"mistakes":"On dit « on the phone », pas « at the phone ».","regions":[],"examples":[{"en":"She's on the phone.","fr":"Elle est au téléphone."}],"associations":[{"kind":"collocation","en":"phone number","fr":"numéro de téléphone"}]}],"learning_rank":131},
{"lemma":"easy","class":"adjective","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈiːzi","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈiːzi","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":511,"per_million":194.98},{"source":"ngsl-spoken","rank":345,"per_million":220.62}],"senses":[{"translation":"facile","alternatives":[],"definition":"not difficult","explanation":"Qui ne demande pas beaucoup d'effort.","usage":"easy + to + verbe : easy to use.","grammar":"Comparatif : easier. Superlatif : the easiest. Adverbe : easily.","mistakes":null,"regions":[],"examples":[{"en":"This exercise is easy.","fr":"Cet exercice est facile."}],"associations":[{"kind":"collocation","en":"easy to use","fr":"facile à utiliser"},{"kind":"antonym","en":"difficult","fr":"difficile"}]}],"learning_rank":132},
{"lemma":"street","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"striːt","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"striːt","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":535,"per_million":190.55},{"source":"ngsl-spoken","rank":710,"per_million":161.69}],"senses":[{"translation":"rue","alternatives":[],"definition":"a road in a town with houses or shops","explanation":"Une voie en ville. Abréviation dans une adresse : St.","usage":"In the street ou on the street : dans la rue.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"They live on a quiet street.","fr":"Ils habitent dans une rue calme."}],"associations":[{"kind":"collocation","en":"cross the street","fr":"traverser la rue"}]}],"learning_rank":133},
{"lemma":"bring","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"brɪŋ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"brɪŋ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":537,"per_million":186.21},{"source":"ngsl-spoken","rank":221,"per_million":518.97}],"senses":[{"translation":"apporter","alternatives":["amener"],"definition":"to come to a place with something or someone","explanation":"Le mouvement va vers celui qui parle ou vers celui à qui l'on parle.","usage":"Bring + objet, ou bring + personne + objet.","grammar":"Passé et participe passé : brought.","mistakes":"Pour emporter ailleurs, on emploie « take ».","regions":[],"examples":[{"en":"Can you bring some bread?","fr":"Tu peux apporter du pain ?"}],"associations":[{"kind":"collocation","en":"bring a friend","fr":"amener un ami"}]}],"learning_rank":134},
{"lemma":"meet","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"miːt","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"miːt","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":544,"per_million":186.21},{"source":"ngsl-spoken","rank":159,"per_million":558.47}],"senses":[{"translation":"rencontrer","alternatives":["retrouver"],"definition":"to see and speak to someone for the first time, or at a planned time","explanation":"Pour une première rencontre ou un rendez-vous.","usage":"Meet + personne, sans préposition.","grammar":"Passé et participe passé : met.","mistakes":null,"regions":[],"examples":[{"en":"Let's meet at the station.","fr":"Retrouvons-nous à la gare."}],"associations":[{"kind":"collocation","en":"Nice to meet you","fr":"enchanté"}]}],"learning_rank":135},
{"lemma":"father","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈfɑːðə","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈfɑːðər","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":549,"per_million":181.97},{"source":"ngsl-spoken","rank":594,"per_million":165.61}],"senses":[{"translation":"père","alternatives":[],"definition":"a man who has a child","explanation":"Le mot neutre. En famille, on dit « Dad ».","usage":"My, your, his ou her + father.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"Her father cooks very well.","fr":"Son père cuisine très bien."}],"associations":[{"kind":"collocation","en":"father and son","fr":"père et fils"}]}],"learning_rank":136},
{"lemma":"word","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"wɜːd","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"wɜːrd","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":555,"per_million":181.97},{"source":"ngsl-spoken","rank":226,"per_million":389.55}],"senses":[{"translation":"mot","alternatives":[],"definition":"a group of letters or sounds that has a meaning","explanation":"L'unité que l'on trouve dans le dictionnaire.","usage":"The word for + chose : le mot pour dire.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"What does this word mean?","fr":"Que veut dire ce mot ?"}],"associations":[{"kind":"collocation","en":"in other words","fr":"autrement dit"}]}],"learning_rank":137},
{"lemma":"mother","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈmʌðə","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈmʌðər","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":576,"per_million":173.78},{"source":"ngsl-spoken","rank":425,"per_million":200.42}],"senses":[{"translation":"mère","alternatives":[],"definition":"a woman who has a child","explanation":"Le mot neutre. En famille, on dit « Mum », ou « Mom » aux États-Unis.","usage":"My, your, his ou her + mother.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"My mother is a teacher.","fr":"Ma mère est professeure."}],"associations":[{"kind":"collocation","en":"mother and father","fr":"la mère et le père"}]}],"learning_rank":138},
{"lemma":"beautiful","class":"adjective","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈbjuːtɪfəl","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈbjuːtəfəl","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":604,"per_million":165.96}],"senses":[{"translation":"beau","alternatives":["belle","magnifique"],"definition":"very nice to look at or listen to","explanation":"Exprime une admiration forte, pour un lieu, une personne ou une musique.","usage":"Avant le nom, ou après « be ».","grammar":"Comparatif : more beautiful. Superlatif : the most beautiful.","mistakes":"Pour un homme, on dit plutôt « handsome ».","regions":[],"examples":[{"en":"What a beautiful day!","fr":"Quelle belle journée !"}],"associations":[{"kind":"collocation","en":"a beautiful view","fr":"une vue magnifique"}]}],"learning_rank":139},
{"lemma":"learn","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"lɜːn","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"lɜːrn","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":698,"per_million":147.91},{"source":"ngsl-spoken","rank":365,"per_million":286.41}],"senses":[{"translation":"apprendre","alternatives":[],"definition":"to get new knowledge or a new skill","explanation":"C'est l'élève qui « learn ». Le professeur, lui, « teach ».","usage":"learn + nom, ou learn + to + verbe.","grammar":"Passé et participe passé : learned, ou learnt en anglais britannique et australien.","mistakes":"« Il m'apprend l'anglais » se dit « He teaches me English ».","regions":[],"examples":[{"en":"She is learning to drive.","fr":"Elle apprend à conduire."}],"associations":[{"kind":"collocation","en":"learn a language","fr":"apprendre une langue"},{"kind":"collocation","en":"learn by heart","fr":"apprendre par cœur"}]}],"learning_rank":140},
{"lemma":"hot","class":"adjective","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"hɒt","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"hɑːt","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":711,"per_million":144.54},{"source":"ngsl-spoken","rank":675,"per_million":97.64}],"senses":[{"translation":"chaud","alternatives":["très chaud"],"definition":"having a high temperature","explanation":"Plus fort que « warm », qui veut dire tiède ou agréablement chaud.","usage":"Pour la météo : It's hot. Pour une sensation : I'm hot.","grammar":"Comparatif : hotter. Superlatif : the hottest.","mistakes":"« J'ai chaud » se dit « I'm hot », pas « I have hot ».","regions":[],"examples":[{"en":"Be careful, the plate is hot.","fr":"Attention, l'assiette est chaude."}],"associations":[{"kind":"collocation","en":"a hot drink","fr":"une boisson chaude"},{"kind":"antonym","en":"cold","fr":"froid"}]}],"learning_rank":141},
{"lemma":"eat","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"iːt","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"iːt","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":765,"per_million":134.9},{"source":"ngsl-spoken","rank":311,"per_million":203.16}],"senses":[{"translation":"manger","alternatives":[],"definition":"to put food in your mouth and swallow it","explanation":"L'action de se nourrir.","usage":"eat + aliment, ou eat seul.","grammar":"Passé : ate. Participe passé : eaten.","mistakes":"Pour un repas, « have » est plus naturel : have breakfast.","regions":[],"examples":[{"en":"We usually eat at eight.","fr":"Nous mangeons en général à vingt heures."}],"associations":[{"kind":"collocation","en":"eat out","fr":"manger au restaurant"},{"kind":"collocation","en":"eat healthily","fr":"manger sainement"}]}],"learning_rank":142},
{"lemma":"brother","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈbrʌðə","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈbrʌðər","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":801,"per_million":128.82},{"source":"ngsl-spoken","rank":640,"per_million":107.24}],"senses":[{"translation":"frère","alternatives":[],"definition":"a boy or a man who has the same parents as you","explanation":"S'emploie pour un frère plus jeune ou plus âgé.","usage":"My, your, his ou her + brother.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"I have two brothers.","fr":"J'ai deux frères."}],"associations":[{"kind":"collocation","en":"little brother","fr":"petit frère"}]}],"learning_rank":143},
{"lemma":"door","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"dɔː","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"dɔːr","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":869,"per_million":120.23},{"source":"ngsl-spoken","rank":353,"per_million":164.42}],"senses":[{"translation":"porte","alternatives":[],"definition":"the thing you open to go into a room or a building","explanation":"S'emploie pour une maison, une pièce, une voiture ou un meuble.","usage":"Open, close ou lock + the door.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"Someone is at the door.","fr":"Il y a quelqu'un à la porte."}],"associations":[{"kind":"collocation","en":"front door","fr":"porte d'entrée"}]}],"learning_rank":144},
{"lemma":"walk","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"wɔːk","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"wɔːk","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":891,"per_million":120.23},{"source":"ngsl-spoken","rank":283,"per_million":264.69}],"senses":[{"translation":"marcher","alternatives":["aller à pied"],"definition":"to move on your feet, not fast","explanation":"Se déplacer à pied à une allure normale.","usage":"Walk + direction. Walk to + lieu : y aller à pied.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"I walk to school.","fr":"Je vais à l'école à pied."}],"associations":[{"kind":"collocation","en":"walk home","fr":"rentrer à pied"}]}],"learning_rank":145},
{"lemma":"difficult","class":"adjective","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈdɪfɪkəlt","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈdɪfəkəlt","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":903,"per_million":117.49},{"source":"ngsl-spoken","rank":418,"per_million":219.04}],"senses":[{"translation":"difficile","alternatives":[],"definition":"not easy to do or understand","explanation":"Qui demande un effort. « Hard » a le même sens, en plus courant.","usage":"difficult + to + verbe ; difficult + for + personne.","grammar":"Comparatif : more difficult. Superlatif : the most difficult.","mistakes":null,"regions":[],"examples":[{"en":"English spelling is difficult.","fr":"L'orthographe anglaise est difficile."}],"associations":[{"kind":"collocation","en":"a difficult decision","fr":"une décision difficile"},{"kind":"antonym","en":"easy","fr":"facile"}]}],"learning_rank":146},
{"lemma":"listen","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈlɪsən","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈlɪsən","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":929,"per_million":114.82},{"source":"ngsl-spoken","rank":446,"per_million":276.37}],"senses":[{"translation":"écouter","alternatives":[],"definition":"to pay attention to a sound","explanation":"On fait attention à ce que l'on entend.","usage":"Listen + to + ce que l'on écoute.","grammar":null,"mistakes":"Il faut « to » avant le complément : listen to music, pas « listen music ».","regions":[],"examples":[{"en":"I listen to the radio in the car.","fr":"J'écoute la radio dans la voiture."}],"associations":[{"kind":"collocation","en":"listen to music","fr":"écouter de la musique"}]}],"learning_rank":147},
{"lemma":"sleep","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"sliːp","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"sliːp","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":957,"per_million":112.2},{"source":"ngsl-spoken","rank":597,"per_million":92.02}],"senses":[{"translation":"dormir","alternatives":[],"definition":"to rest with your eyes closed, usually at night","explanation":"Décrit le fait de dormir, pas le moment où l'on s'endort.","usage":"Sleep seul, ou avec une durée ou un adverbe.","grammar":"Passé et participe passé : slept.","mistakes":"S'endormir se dit « fall asleep ».","regions":[],"examples":[{"en":"Did you sleep well?","fr":"Tu as bien dormi ?"}],"associations":[{"kind":"collocation","en":"sleep well","fr":"bien dormir"}]}],"learning_rank":148},
{"lemma":"table","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈteɪbəl","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈteɪbəl","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":958,"per_million":112.2},{"source":"ngsl-spoken","rank":462,"per_million":132.65}],"senses":[{"translation":"table","alternatives":[],"definition":"a piece of furniture with a flat top and legs","explanation":"Le meuble sur lequel on mange ou travaille.","usage":"On the table : sur la table. At the table : à table.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"Your keys are on the table.","fr":"Tes clés sont sur la table."}],"associations":[{"kind":"collocation","en":"book a table","fr":"réserver une table"}]}],"learning_rank":149},
{"lemma":"speak","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"spiːk","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"spiːk","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":1004,"per_million":107.15},{"source":"ngsl-spoken","rank":268,"per_million":476.61}],"senses":[{"translation":"parler","alternatives":[],"definition":"to use your voice to say words, or to be able to use a language","explanation":"S'emploie surtout pour les langues, et dans des situations un peu formelles.","usage":"speak + langue ; speak to + personne.","grammar":"Passé : spoke. Participe passé : spoken.","mistakes":"Pas de « the » devant une langue : She speaks English.","regions":[],"examples":[{"en":"Do you speak French?","fr":"Parlez-vous français ?"}],"associations":[{"kind":"collocation","en":"speak English","fr":"parler anglais"},{"kind":"collocation","en":"speak slowly","fr":"parler lentement"}]}],"learning_rank":150},
{"lemma":"write","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"raɪt","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"raɪt","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":1008,"per_million":107.15},{"source":"ngsl-spoken","rank":183,"per_million":592.81}],"senses":[{"translation":"écrire","alternatives":[],"definition":"to make words on paper or on a screen","explanation":"S'emploie pour un texte, un message ou un nom.","usage":"Write + texte. Write to + personne.","grammar":"Passé : wrote. Participe passé : written.","mistakes":null,"regions":[],"examples":[{"en":"Please write your name here.","fr":"Écrivez votre nom ici, s'il vous plaît."}],"associations":[{"kind":"collocation","en":"write an email","fr":"écrire un e-mail"}]}],"learning_rank":151},
{"lemma":"cold","class":"adjective","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"kəʊld","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"koʊld","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":1013,"per_million":104.71},{"source":"ngsl-spoken","rank":622,"per_million":101.37}],"senses":[{"translation":"froid","alternatives":[],"definition":"having a low temperature","explanation":"Pour la météo, un objet ou une sensation.","usage":"Pour la météo : It's cold. Pour une sensation : I'm cold.","grammar":"Comparatif : colder. Superlatif : the coldest.","mistakes":"« J'ai froid » se dit « I'm cold ». « I have a cold » veut dire « j'ai un rhume ».","regions":[],"examples":[{"en":"It's cold outside.","fr":"Il fait froid dehors."}],"associations":[{"kind":"collocation","en":"a cold drink","fr":"une boisson fraîche"},{"kind":"antonym","en":"hot","fr":"chaud"}]}],"learning_rank":152},
{"lemma":"tomorrow","class":"adverb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"təˈmɒˌrəʊ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"təˈmɑːˌroʊ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":1032,"per_million":104.71},{"source":"ngsl-spoken","rank":341,"per_million":213.32}],"senses":[{"translation":"demain","alternatives":[],"definition":"on the day after today","explanation":"Le jour qui suit aujourd'hui.","usage":"En début ou en fin de phrase, sans préposition.","grammar":null,"mistakes":"Attention à l'orthographe : un seul m et deux r.","regions":[],"examples":[{"en":"See you tomorrow!","fr":"À demain !"}],"associations":[{"kind":"collocation","en":"tomorrow morning","fr":"demain matin"}]}],"learning_rank":153},
{"lemma":"train","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"treɪn","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"treɪn","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":1176,"per_million":91.2},{"source":"ngsl-spoken","rank":371,"per_million":214.09}],"senses":[{"translation":"train","alternatives":[],"definition":"a long vehicle that takes people from station to station","explanation":"Un transport qui roule sur des rails.","usage":"By train : en train. On the train : dans le train.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"The next train is at ten.","fr":"Le prochain train est à dix heures."}],"associations":[{"kind":"collocation","en":"catch a train","fr":"prendre un train"}]}],"learning_rank":154},
{"lemma":"sister","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈsɪstə","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈsɪstər","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":1207,"per_million":89.13},{"source":"ngsl-spoken","rank":645,"per_million":80.61}],"senses":[{"translation":"sœur","alternatives":[],"definition":"a girl or a woman who has the same parents as you","explanation":"S'emploie pour une sœur plus jeune ou plus âgée.","usage":"My, your, his ou her + sister.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"His sister lives in Sydney.","fr":"Sa sœur habite à Sydney."}],"associations":[{"kind":"collocation","en":"big sister","fr":"grande sœur"}]}],"learning_rank":155},
{"lemma":"beach","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"biːtʃ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"biːtʃ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":1263,"per_million":83.18}],"senses":[{"translation":"plage","alternatives":[],"definition":"an area of sand or small stones next to the sea","explanation":"Le bord de mer où l'on se baigne et se repose.","usage":"on the beach : sur la plage ; go to the beach.","grammar":"Pluriel : beaches.","mistakes":"Le son est long, /iː/. Avec un « i » court, on entend une insulte.","regions":[],"examples":[{"en":"Let's go to the beach!","fr":"Allons à la plage !"}],"associations":[{"kind":"collocation","en":"on the beach","fr":"sur la plage"}]}],"learning_rank":156},
{"lemma":"colour","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈkʌlə","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈkʌlər","spelling":"color","source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":1298,"per_million":81.28},{"source":"ngsl-spoken","rank":503,"per_million":115.38}],"senses":[{"translation":"couleur","alternatives":[],"definition":"red, blue, green, yellow, etc.","explanation":"S'écrit « colour » en anglais britannique et australien, « color » en anglais américain.","usage":"What colour is + nom ?","grammar":"Pluriel : colours.","mistakes":"On demande « What colour is your car? », sans « of » au début.","regions":[],"examples":[{"en":"What colour is your car?","fr":"De quelle couleur est ta voiture ?"}],"associations":[{"kind":"collocation","en":"bright colours","fr":"des couleurs vives"}]}],"learning_rank":157},
{"lemma":"drink","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"drɪŋk","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"drɪŋk","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":1334,"per_million":79.43},{"source":"ngsl-spoken","rank":473,"per_million":115.11}],"senses":[{"translation":"boire","alternatives":[],"definition":"to take liquid into your mouth and swallow it","explanation":"Sans complément, « drink » peut vouloir dire boire de l'alcool.","usage":"drink + boisson.","grammar":"Passé : drank. Participe passé : drunk.","mistakes":null,"regions":[],"examples":[{"en":"I drink a lot of water.","fr":"Je bois beaucoup d'eau."}],"associations":[{"kind":"collocation","en":"drink coffee","fr":"boire du café"}]}],"learning_rank":158},
{"lemma":"sit","class":"verb","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"sɪt","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"sɪt","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":1355,"per_million":79.43},{"source":"ngsl-spoken","rank":220,"per_million":338.01}],"senses":[{"translation":"s'asseoir","alternatives":["être assis"],"definition":"to rest on a chair, on the floor, etc.","explanation":"Décrit la position assise ou le fait de s'asseoir.","usage":"Sit + lieu. Pour l'action de s'asseoir, on dit souvent « sit down ».","grammar":"Passé et participe passé : sat. En -ing : sitting, avec deux t.","mistakes":null,"regions":[],"examples":[{"en":"She is sitting next to me.","fr":"Elle est assise à côté de moi."}],"associations":[{"kind":"collocation","en":"sit on a chair","fr":"s'asseoir sur une chaise"}]}],"learning_rank":159},
{"lemma":"shop","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ʃɒp","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ʃɑːp","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":1408,"per_million":75.86},{"source":"ngsl-spoken","rank":388,"per_million":134.1}],"senses":[{"translation":"magasin","alternatives":["boutique"],"definition":"a place where you buy things","explanation":"Le mot britannique et australien. Aux États-Unis, on dit plutôt « store ».","usage":"At the shop : au magasin.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"The shop is open on Sunday.","fr":"Le magasin est ouvert le dimanche."}],"associations":[{"kind":"collocation","en":"coffee shop","fr":"café"},{"kind":"synonym","en":"store","fr":"magasin"}]}],"learning_rank":160},
{"lemma":"coffee","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈkɒfi","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈkɑːfi","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":1448,"per_million":72.44}],"senses":[{"translation":"café","alternatives":[],"definition":"a hot brown drink that many people have in the morning","explanation":"La boisson. Le lieu se dit « café » ou « coffee shop ».","usage":"Some coffee pour la boisson en général, a coffee pour une tasse.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"Would you like a coffee?","fr":"Tu veux un café ?"}],"associations":[{"kind":"collocation","en":"a cup of coffee","fr":"une tasse de café"}]}],"learning_rank":161},
{"lemma":"bus","class":"noun","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"bʌs","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"bʌs","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":1554,"per_million":67.61},{"source":"ngsl-spoken","rank":720,"per_million":71.73}],"senses":[{"translation":"bus","alternatives":["autobus"],"definition":"a large vehicle that takes many people along a road","explanation":"Un transport en commun qui roule sur la route.","usage":"By bus : en bus. On the bus : dans le bus.","grammar":"Pluriel : buses.","mistakes":"On monte « on the bus », pas « in the bus ».","regions":[],"examples":[{"en":"I go to work by bus.","fr":"Je vais au travail en bus."}],"associations":[{"kind":"collocation","en":"bus stop","fr":"arrêt de bus"}]}],"learning_rank":162},
{"lemma":"tired","class":"adjective","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈtaɪəd","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈtaɪərd","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":2021,"per_million":51.29}],"senses":[{"translation":"fatigué","alternatives":[],"definition":"feeling that you need to rest or sleep","explanation":"Décrit la fatigue physique ou mentale.","usage":"Après « be », « feel » ou « look ».","grammar":"« Tired of » signifie en avoir assez de.","mistakes":"Ne confonds pas « tired » (fatigué) et « tiring » (fatigant).","regions":[],"examples":[{"en":"I was tired after work.","fr":"J'étais fatigué après le travail."}],"associations":[{"kind":"collocation","en":"tired of something","fr":"lassé de quelque chose"}]}],"learning_rank":163},
{"lemma":"expensive","class":"adjective","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ɪkˈspensɪv","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ɪkˈspensɪv","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":2071,"per_million":48.98}],"senses":[{"translation":"cher","alternatives":["coûteux"],"definition":"costing a lot of money","explanation":"Décrit un prix élevé.","usage":"Avant le nom, ou après « be ».","grammar":"Comparatif : more expensive.","mistakes":"Une personne qui t'est chère est « dear », pas « expensive ».","regions":[],"examples":[{"en":"Houses are expensive here.","fr":"Les maisons sont chères ici."}],"associations":[{"kind":"collocation","en":"too expensive","fr":"trop cher"},{"kind":"antonym","en":"cheap","fr":"bon marché"}]}],"learning_rank":164},
{"lemma":"hungry","class":"adjective","kind":"word","register":"neutral","level":"A1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈhʌŋɡri","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈhʌŋɡri","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":3307,"per_million":28.18}],"senses":[{"translation":"affamé","alternatives":["qui a faim"],"definition":"wanting to eat","explanation":"« Avoir faim » se dit avec « be ».","usage":"Be + hungry.","grammar":null,"mistakes":"On dit « I'm hungry », pas « I have hungry ».","regions":[],"examples":[{"en":"Are you hungry?","fr":"Tu as faim ?"}],"associations":[{"kind":"collocation","en":"get hungry","fr":"commencer à avoir faim"}]}],"learning_rank":165},
{"lemma":"get up","class":"verb","kind":"phrasal_verb","register":"neutral","level":"A1","level_source":"redaction","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ɡet ʌp","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ɡet ʌp","spelling":null,"source":"cmudict"}],"frequencies":[],"senses":[{"translation":"se lever","alternatives":[],"definition":"to get out of bed, or to stand up","explanation":"Se mettre debout, surtout le matin en sortant du lit.","usage":"Sans complément : I get up at seven.","grammar":"Passé : got up. Ne se sépare pas dans ce sens.","mistakes":"« Wake up » veut dire se réveiller, « get up » se lever.","regions":[],"examples":[{"en":"I get up at six every day.","fr":"Je me lève à six heures tous les jours."}],"associations":[{"kind":"collocation","en":"get up early","fr":"se lever tôt"}]}],"learning_rank":166},
{"lemma":"wake up","class":"verb","kind":"phrasal_verb","register":"neutral","level":"A1","level_source":"redaction","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"weɪk ʌp","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"weɪk ʌp","spelling":null,"source":"cmudict"}],"frequencies":[],"senses":[{"translation":"se réveiller","alternatives":["réveiller"],"definition":"to stop sleeping, or to make someone stop sleeping","explanation":"Passer du sommeil à l'éveil, ou réveiller quelqu'un.","usage":"wake up seul, ou wake + personne + up.","grammar":"Passé : woke up. Séparable ; avec un pronom, la séparation est obligatoire : wake me up.","mistakes":"On dit « wake me up », pas « wake up me ».","regions":[],"examples":[{"en":"Can you wake me up at eight?","fr":"Peux-tu me réveiller à huit heures ?"}],"associations":[{"kind":"collocation","en":"wake up late","fr":"se réveiller tard"}]}],"learning_rank":167},
{"lemma":"look for","class":"verb","kind":"phrasal_verb","register":"neutral","level":"A1","level_source":"redaction","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"lʊk fɔː","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"lʊk fɔːr","spelling":null,"source":"cmudict"}],"frequencies":[],"senses":[{"translation":"chercher","alternatives":[],"definition":"to try to find someone or something","explanation":"L'action de chercher. Quand on trouve, on emploie « find ».","usage":"look for + nom ou pronom.","grammar":"Inséparable : look for it, et non « look it for ».","mistakes":null,"regions":[],"examples":[{"en":"I'm looking for my glasses.","fr":"Je cherche mes lunettes."}],"associations":[{"kind":"collocation","en":"look for a job","fr":"chercher un travail"}]}],"learning_rank":168},
{"lemma":"of course","class":"other","kind":"expression","register":"neutral","level":"A1","level_source":"redaction","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ɒv kɔːs","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ʌv kɔːrs","spelling":null,"source":"cmudict"}],"frequencies":[],"senses":[{"translation":"bien sûr","alternatives":[],"definition":"used to say yes, or to show that something is clear or not surprising","explanation":"Réponse positive et polie, ou évidence.","usage":"Seul comme réponse, ou en début de phrase.","grammar":null,"mistakes":"S'écrit en deux mots. Le contraire est « of course not ».","regions":[],"examples":[{"en":"Can I sit here? Of course!","fr":"Je peux m'asseoir ici ? Bien sûr !"}],"associations":[{"kind":"collocation","en":"of course not","fr":"bien sûr que non"}]}],"learning_rank":169},
{"lemma":"How are you?","class":"other","kind":"expression","register":"neutral","level":"A1","level_source":"redaction","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"haʊ ɑː juː","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"haʊ ɑːr juː","spelling":null,"source":"cmudict"}],"frequencies":[],"senses":[{"translation":"Comment vas-tu ?","alternatives":["Comment allez-vous ?"],"definition":"used to ask about someone's health, or simply to be friendly","explanation":"Salutation de politesse. On attend en général une réponse courte.","usage":"Après « hello ». Réponse habituelle : I'm fine, thanks. And you?","grammar":null,"mistakes":"Ne confonds pas avec « How old are you? », qui demande l'âge.","regions":[],"examples":[{"en":"Hi Emma, how are you?","fr":"Salut Emma, comment vas-tu ?"}],"associations":[{"kind":"collocation","en":"I'm fine, thanks","fr":"ça va bien, merci"}]}],"learning_rank":170},
{"lemma":"See you later!","class":"other","kind":"expression","register":"informal","level":"A1","level_source":"redaction","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"siː juː ˈleɪtə","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"siː juː ˈleɪtər","spelling":null,"source":"cmudict"}],"frequencies":[],"senses":[{"translation":"À plus tard !","alternatives":[],"definition":"used to say goodbye to someone you will see again","explanation":"Façon amicale de dire au revoir, même sans rendez-vous précis.","usage":"En fin de conversation. On peut remplacer « later » : See you tomorrow!","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"I have to go. See you later!","fr":"Je dois y aller. À plus tard !"}],"associations":[{"kind":"collocation","en":"see you soon","fr":"à bientôt"},{"kind":"collocation","en":"see you tomorrow","fr":"à demain"}]}],"learning_rank":171},
{"lemma":"however","class":"adverb","kind":"word","register":"formal","level":"A2","level_source":"cefr-j","categories":["connecteurs-logiques"],"pronunciations":[{"accent":"en-GB","ipa":"ˌhaʊˈevə","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˌhaʊˈevər","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":237,"per_million":380.19}],"senses":[{"translation":"cependant","alternatives":["toutefois"],"definition":"used to add a fact that seems different from what you have just said","explanation":"Marque une opposition entre deux phrases, surtout à l'écrit.","usage":"Souvent en début de phrase, suivi d'une virgule.","grammar":null,"mistakes":"Il ne relie pas deux phrases comme « but » : il faut un point ou un point-virgule avant.","regions":[],"examples":[{"en":"The hotel was expensive. However, the service was poor.","fr":"L'hôtel était cher. Cependant, le service était médiocre."}],"associations":[{"kind":"collocation","en":"however hard you try","fr":"quels que soient tes efforts"},{"kind":"synonym","en":"but","fr":"mais"}]}],"learning_rank":172},
{"lemma":"call","class":"verb","kind":"word","register":"neutral","level":"A2","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"kɔːl","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"kɔːl","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":287,"per_million":323.59},{"source":"ngsl-spoken","rank":118,"per_million":1276.6}],"senses":[{"translation":"appeler","alternatives":["téléphoner à"],"definition":"to speak to someone by phone","explanation":"Le mot courant pour « téléphoner à quelqu'un ».","usage":"Call + personne, sans préposition.","grammar":null,"mistakes":"On dit « call me », pas « call to me ».","regions":[],"examples":[{"en":"I'll call you tonight.","fr":"Je t'appellerai ce soir."}],"associations":[{"kind":"collocation","en":"call the police","fr":"appeler la police"}]},{"translation":"appeler","alternatives":["nommer"],"definition":"to give someone or something a name","explanation":"Sert à donner ou à indiquer un nom.","usage":"Call + personne ou chose + nom. Au passif : be called.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"My dog is called Max.","fr":"Mon chien s'appelle Max."}],"associations":[{"kind":"collocation","en":"What is it called?","fr":"Comment ça s'appelle ?"}]}],"learning_rank":173},
{"lemma":"try","class":"verb","kind":"word","register":"neutral","level":"A2","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"traɪ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"traɪ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":299,"per_million":316.23},{"source":"ngsl-spoken","rank":109,"per_million":1143.61}],"senses":[{"translation":"essayer","alternatives":["tenter"],"definition":"to make an effort to do something","explanation":"On fait un effort, sans être sûr de réussir.","usage":"Try + to + verbe.","grammar":"He tries. Passé et participe passé : tried.","mistakes":null,"regions":[],"examples":[{"en":"Try to speak slowly.","fr":"Essaie de parler lentement."}],"associations":[{"kind":"collocation","en":"try hard","fr":"faire de gros efforts"}]},{"translation":"goûter","alternatives":["tester"],"definition":"to eat, drink or use something to see if you like it","explanation":"On découvre un plat, une boisson ou un objet.","usage":"Try + nom.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"Do you want to try my soup?","fr":"Tu veux goûter ma soupe ?"}],"associations":[{"kind":"collocation","en":"try something new","fr":"essayer quelque chose de nouveau"}]}],"learning_rank":174},
{"lemma":"actually","class":"adverb","kind":"word","register":"neutral","level":"A2","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈæktʃʊəli","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈækˌtʃuːəli","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":302,"per_million":309.03},{"source":"ngsl-spoken","rank":97,"per_million":1035.68}],"senses":[{"translation":"en fait","alternatives":["en réalité"],"definition":"used to say what is really true, often when it is surprising","explanation":"Sert à corriger une idée ou à donner une information inattendue.","usage":"En début de phrase, avant le verbe, ou en fin de phrase à l'oral.","grammar":null,"mistakes":"Faux ami : « actuellement » se dit « currently » ou « at the moment ».","regions":[],"examples":[{"en":"Actually, I don't drink coffee.","fr":"En fait, je ne bois pas de café."}],"associations":[{"kind":"collocation","en":"not actually","fr":"pas vraiment"},{"kind":"synonym","en":"in fact","fr":"en fait"}]}],"learning_rank":175},
{"lemma":"country","class":"noun","kind":"word","register":"neutral","level":"A2","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈkʌntri","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈkʌntri","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":313,"per_million":302},{"source":"ngsl-spoken","rank":276,"per_million":745.25}],"senses":[{"translation":"pays","alternatives":[],"definition":"an area of land that has its own government","explanation":"Un État, comme la France ou l'Australie.","usage":"in + pays, sans article le plus souvent : in France.","grammar":"Pluriel : countries.","mistakes":null,"regions":[],"examples":[{"en":"Which countries have you visited?","fr":"Quels pays as-tu visités ?"}],"associations":[{"kind":"collocation","en":"a foreign country","fr":"un pays étranger"}]},{"translation":"campagne","alternatives":[],"definition":"land that is outside towns and cities","explanation":"Avec « the », le mot désigne la campagne, par opposition à la ville.","usage":"in the country.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"They live in the country.","fr":"Ils vivent à la campagne."}],"associations":[{"kind":"collocation","en":"in the country","fr":"à la campagne"}]}],"learning_rank":176},
{"lemma":"understand","class":"verb","kind":"word","register":"neutral","level":"A2","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"ˌʌndəˈstænd","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˌʌndərˈstænd","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":427,"per_million":234.42},{"source":"ngsl-spoken","rank":230,"per_million":448.44}],"senses":[{"translation":"comprendre","alternatives":[],"definition":"to know what something means","explanation":"Saisir le sens d'une phrase, d'une idée ou d'une situation.","usage":"understand + nom ou personne, ou understand + why, how, what.","grammar":"Passé et participe passé : understood. Pas de forme en -ing dans l'usage courant.","mistakes":null,"regions":[],"examples":[{"en":"Sorry, I don't understand.","fr":"Désolé, je ne comprends pas."}],"associations":[{"kind":"collocation","en":"understand the question","fr":"comprendre la question"}]}],"learning_rank":177},
{"lemma":"although","class":"conjunction","kind":"word","register":"neutral","level":"A2","level_source":"cefr-j","categories":["connecteurs-logiques"],"pronunciations":[{"accent":"en-GB","ipa":"ˌɔːlˈðəʊ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˌɔːlˈðoʊ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":498,"per_million":199.53},{"source":"ngsl-spoken","rank":489,"per_million":147.27}],"senses":[{"translation":"bien que","alternatives":["même si"],"definition":"used to say that one fact does not stop another fact from being true","explanation":"Introduit une concession, à l'écrit comme à l'oral.","usage":"Although + sujet + verbe, en début ou en milieu de phrase.","grammar":"Suivi d'un verbe conjugué normalement, sans équivalent du subjonctif.","mistakes":"Pas de « but » dans la même phrase : Although it was raining, we went out.","regions":[],"examples":[{"en":"Although it was raining, we went outside.","fr":"Même s'il pleuvait, nous sommes sortis."}],"associations":[{"kind":"collocation","en":"although I like it","fr":"même si j'aime ça"},{"kind":"synonym","en":"even though","fr":"même si"}]}],"learning_rank":178},
{"lemma":"experience","class":"noun","kind":"word","register":"neutral","level":"A2","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ɪkˈspɪərɪəns","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ɪkˈspɪriəns","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":541,"per_million":186.21},{"source":"ngsl-spoken","rank":444,"per_million":262.37}],"senses":[{"translation":"expérience","alternatives":[],"definition":"knowledge or skill you get from doing something","explanation":"Ce qu'on a appris en pratiquant.","usage":"experience in ou of + domaine.","grammar":"Indénombrable dans ce sens : I have experience, sans « an ».","mistakes":"Une expérience scientifique se dit « an experiment ».","regions":[],"examples":[{"en":"Do you have any experience in sales?","fr":"Avez-vous de l'expérience dans la vente ?"}],"associations":[{"kind":"collocation","en":"work experience","fr":"expérience professionnelle"}]},{"translation":"expérience","alternatives":["moment vécu"],"definition":"something that happens to you","explanation":"Un événement qu'on a vécu.","usage":"an experience + adjectif placé avant : a great experience.","grammar":"Dénombrable dans ce sens.","mistakes":null,"regions":[],"examples":[{"en":"Travelling alone was a great experience.","fr":"Voyager seul a été une belle expérience."}],"associations":[{"kind":"collocation","en":"a bad experience","fr":"une mauvaise expérience"}]}],"learning_rank":179},
{"lemma":"send","class":"verb","kind":"word","register":"neutral","level":"A2","level_source":"cefr-j","categories":["verbes-irreguliers"],"pronunciations":[{"accent":"en-GB","ipa":"send","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"send","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":817,"per_million":128.82},{"source":"ngsl-spoken","rank":279,"per_million":320}],"senses":[{"translation":"envoyer","alternatives":[],"definition":"to make something go to another person or place","explanation":"S'emploie pour un message, une lettre, un colis ou de l'argent.","usage":"Send + personne + objet, ou send + objet + to + personne.","grammar":"Passé et participe passé : sent.","mistakes":null,"regions":[],"examples":[{"en":"I sent you a message.","fr":"Je t'ai envoyé un message."}],"associations":[{"kind":"collocation","en":"send an email","fr":"envoyer un e-mail"}]}],"learning_rank":180},
{"lemma":"opportunity","class":"noun","kind":"word","register":"neutral","level":"A2","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˌɒpəˈtjuːnɪti","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˌɑːpərˈtuːnəti","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":1201,"per_million":89.13},{"source":"ngsl-spoken","rank":558,"per_million":167.98}],"senses":[{"translation":"occasion","alternatives":["possibilité"],"definition":"a chance to do something","explanation":"Un moment favorable pour faire quelque chose.","usage":"an opportunity + to + verbe.","grammar":"Pluriel : opportunities.","mistakes":"« Une voiture d'occasion » se dit « a second-hand car ».","regions":[],"examples":[{"en":"It's a great opportunity to learn.","fr":"C'est une excellente occasion d'apprendre."}],"associations":[{"kind":"collocation","en":"miss an opportunity","fr":"manquer une occasion"},{"kind":"collocation","en":"job opportunities","fr":"possibilités d'emploi"}]}],"learning_rank":181},
{"lemma":"advice","class":"noun","kind":"word","register":"neutral","level":"A2","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ədˈvaɪs","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ædˈvaɪs","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":1382,"per_million":75.86}],"senses":[{"translation":"conseils","alternatives":["conseil"],"definition":"an opinion about what someone should do","explanation":"Ce qu'on dit à quelqu'un pour l'aider à décider.","usage":"give advice, ask for advice, advice on + sujet.","grammar":"Indénombrable : some advice, a piece of advice.","mistakes":"On ne dit ni « an advice » ni « advices ». Le verbe s'écrit « advise ».","regions":[],"examples":[{"en":"Can you give me some advice?","fr":"Peux-tu me donner des conseils ?"}],"associations":[{"kind":"collocation","en":"follow someone's advice","fr":"suivre les conseils de quelqu'un"},{"kind":"collocation","en":"a piece of advice","fr":"un conseil"}]}],"learning_rank":182},
{"lemma":"therefore","class":"adverb","kind":"word","register":"formal","level":"A2","level_source":"cefr-j","categories":["connecteurs-logiques"],"pronunciations":[{"accent":"en-GB","ipa":"ˈðeəˌfɔː","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈðerˌfɔːr","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":1440,"per_million":74.13},{"source":"ngsl-spoken","rank":699,"per_million":80.31}],"senses":[{"translation":"donc","alternatives":["par conséquent"],"definition":"for that reason","explanation":"Introduit une conséquence logique, dans un style soutenu.","usage":"En début de phrase, ou avant le verbe.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"He was ill and therefore could not come.","fr":"Il était malade et n'a donc pas pu venir."}],"associations":[{"kind":"collocation","en":"and therefore","fr":"et par conséquent"},{"kind":"synonym","en":"so","fr":"donc"}]}],"learning_rank":183},
{"lemma":"improve","class":"verb","kind":"word","register":"neutral","level":"A2","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ɪmˈpruːv","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˌɪmˈpruːv","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":1696,"per_million":61.66}],"senses":[{"translation":"améliorer","alternatives":["s'améliorer"],"definition":"to become better, or to make something better","explanation":"S'emploie pour une compétence, une situation ou un objet qui devient meilleur.","usage":"improve + nom, ou sujet + improve sans complément.","grammar":null,"mistakes":"« S'améliorer » se dit « improve », sans « myself ».","regions":[],"examples":[{"en":"My English is improving.","fr":"Mon anglais s'améliore."}],"associations":[{"kind":"collocation","en":"improve your English","fr":"améliorer son anglais"},{"kind":"synonym","en":"get better","fr":"s'améliorer"}]}],"learning_rank":184},
{"lemma":"cheap","class":"adjective","kind":"word","register":"neutral","level":"A2","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"tʃiːp","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"tʃiːp","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":1989,"per_million":51.29},{"source":"ngsl-spoken","rank":707,"per_million":67.8}],"senses":[{"translation":"bon marché","alternatives":["pas cher"],"definition":"not costing much money","explanation":"Décrit un prix bas. Peut aussi suggérer une mauvaise qualité.","usage":"Avant le nom, ou après « be ».","grammar":"Comparatif : cheaper. Superlatif : the cheapest.","mistakes":null,"regions":[],"examples":[{"en":"This restaurant is good and cheap.","fr":"Ce restaurant est bon et pas cher."}],"associations":[{"kind":"collocation","en":"a cheap hotel","fr":"un hôtel bon marché"},{"kind":"antonym","en":"expensive","fr":"cher"}]}],"learning_rank":185},
{"lemma":"achieve","class":"verb","kind":"word","register":"neutral","level":"A2","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"əˈtʃiːv","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"əˈtʃiːv","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":2607,"per_million":37.15}],"senses":[{"translation":"atteindre","alternatives":["réussir","accomplir"],"definition":"to succeed in doing something after a lot of effort","explanation":"Obtenir un résultat voulu, grâce à un effort.","usage":"achieve + but, résultat ou succès.","grammar":null,"mistakes":"Faux ami : « achever » se dit « finish » ou « complete ».","regions":[],"examples":[{"en":"She achieved her goal.","fr":"Elle a atteint son objectif."}],"associations":[{"kind":"collocation","en":"achieve a goal","fr":"atteindre un objectif"},{"kind":"collocation","en":"achieve success","fr":"réussir"}]}],"learning_rank":186},
{"lemma":"turn off","class":"verb","kind":"phrasal_verb","register":"neutral","level":"A2","level_source":"redaction","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"tɜːn ɒf","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"tɜːrn ɔːf","spelling":null,"source":"cmudict"}],"frequencies":[],"senses":[{"translation":"éteindre","alternatives":["couper"],"definition":"to stop a machine, a light or water","explanation":"Arrêter un appareil, une lumière ou un robinet.","usage":"turn off + nom, ou turn + nom + off.","grammar":"Séparable ; avec un pronom, la séparation est obligatoire : turn it off.","mistakes":"On ne dit pas « close the light ».","regions":[],"examples":[{"en":"Turn off the lights before you leave.","fr":"Éteins les lumières avant de partir."}],"associations":[{"kind":"collocation","en":"turn off the tap","fr":"fermer le robinet"},{"kind":"antonym","en":"turn on","fr":"allumer"}]}],"learning_rank":187},
{"lemma":"grow up","class":"verb","kind":"phrasal_verb","register":"neutral","level":"A2","level_source":"redaction","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ɡrəʊ ʌp","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ɡroʊ ʌp","spelling":null,"source":"cmudict"}],"frequencies":[],"senses":[{"translation":"grandir","alternatives":[],"definition":"to change from a child to an adult","explanation":"Devenir adulte, ou passer son enfance quelque part.","usage":"grow up + in + lieu.","grammar":"Passé : grew up. Participe passé : grown up. Sans complément.","mistakes":"Pour élever un enfant, on dit « bring up » ou « raise ».","regions":[],"examples":[{"en":"I grew up in a small village.","fr":"J'ai grandi dans un petit village."}],"associations":[{"kind":"collocation","en":"grow up together","fr":"grandir ensemble"}]}],"learning_rank":188},
{"lemma":"it depends","class":"other","kind":"expression","register":"neutral","level":"A2","level_source":"redaction","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ɪt dɪˈpendz","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ɪt dɪˈpendz","spelling":null,"source":"cmudict"}],"frequencies":[],"senses":[{"translation":"ça dépend","alternatives":[],"definition":"used when the answer is not always the same","explanation":"Réponse prudente quand plusieurs réponses sont possibles.","usage":"Seul, ou suivi de « on » + nom.","grammar":null,"mistakes":"On dit « It depends on the weather », pas « of the weather ».","regions":[],"examples":[{"en":"It depends on the weather.","fr":"Ça dépend du temps."}],"associations":[{"kind":"collocation","en":"it depends on","fr":"ça dépend de"}]}],"learning_rank":189},
{"lemma":"no worries","class":"other","kind":"expression","register":"informal","level":"A2","level_source":"redaction","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"nəʊ ˈwʌriz","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"noʊ ˈwɜːriz","spelling":null,"source":"cmudict"}],"frequencies":[],"senses":[{"translation":"pas de souci","alternatives":["de rien"],"definition":"used to say that something is not a problem, or to answer thank you","explanation":"Très courant en Australie, pour répondre à un merci ou à une excuse.","usage":"Seul, en réponse. Dans un cadre formel, on préfère « You're welcome ».","grammar":null,"mistakes":null,"regions":["en-AU","en-GB"],"examples":[{"en":"Thanks for your help! No worries.","fr":"Merci pour ton aide ! Pas de souci."}],"associations":[{"kind":"collocation","en":"no worries, mate","fr":"pas de souci, mon ami"},{"kind":"synonym","en":"no problem","fr":"pas de problème"}]}],"learning_rank":190},
{"lemma":"sometimes","class":"adverb","kind":"word","register":"neutral","level":"B1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈsʌmˌtaɪmz","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈsʌmˌtaɪmz","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":533,"per_million":190.55},{"source":"ngsl-spoken","rank":332,"per_million":248.84}],"senses":[{"translation":"parfois","alternatives":["quelquefois"],"definition":"on some days or at some times, but not always","explanation":"Une fréquence moyenne, entre « often » et « never ».","usage":"En début de phrase, ou avant le verbe principal.","grammar":null,"mistakes":"Toujours avec un s à la fin dans ce sens.","regions":[],"examples":[{"en":"Sometimes I walk to work.","fr":"Parfois, je vais au travail à pied."}],"associations":[{"kind":"collocation","en":"sometimes I think","fr":"parfois, je pense"}]}],"learning_rank":191},
{"lemma":"eventually","class":"adverb","kind":"word","register":"neutral","level":"B1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ɪˈventʃʊəli","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ɪˈventʃəwəli","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":1394,"per_million":75.86}],"senses":[{"translation":"finalement","alternatives":["à la longue"],"definition":"after a long time or a lot of effort","explanation":"Quelque chose finit par arriver.","usage":"Avant le verbe, ou en début ou fin de phrase.","grammar":null,"mistakes":"Faux ami : « éventuellement » se dit « possibly » ou « if necessary ».","regions":[],"examples":[{"en":"We eventually found the hotel.","fr":"Nous avons fini par trouver l'hôtel."}],"associations":[{"kind":"collocation","en":"eventually become","fr":"finir par devenir"}]}],"learning_rank":192},
{"lemma":"reliable","class":"adjective","kind":"word","register":"neutral","level":"B1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"rɪˈlaɪəbəl","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"rɪˈlaɪəbəl","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":4404,"per_million":19.5}],"senses":[{"translation":"fiable","alternatives":["digne de confiance"],"definition":"that you can trust to work well or to do what you expect","explanation":"Pour une personne, une machine ou une source sur laquelle on peut compter.","usage":"Avant le nom, ou après « be ».","grammar":"Comparatif : more reliable. Contraire : unreliable.","mistakes":null,"regions":[],"examples":[{"en":"I need a reliable car.","fr":"J'ai besoin d'une voiture fiable."}],"associations":[{"kind":"collocation","en":"a reliable source","fr":"une source fiable"}]}],"learning_rank":193},
{"lemma":"nevertheless","class":"adverb","kind":"word","register":"formal","level":"B1","level_source":"cefr-j","categories":["connecteurs-logiques"],"pronunciations":[{"accent":"en-GB","ipa":"ˌnevəðəˈles","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˌnevərðəˈles","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":4692,"per_million":17.78}],"senses":[{"translation":"néanmoins","alternatives":["malgré tout"],"definition":"in spite of what has just been said","explanation":"Marque une opposition forte, surtout à l'écrit.","usage":"Souvent en début de phrase, suivi d'une virgule.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"The task was hard. Nevertheless, they finished on time.","fr":"La tâche était difficile. Ils ont néanmoins terminé à temps."}],"associations":[{"kind":"collocation","en":"but nevertheless","fr":"mais malgré tout"},{"kind":"synonym","en":"however","fr":"cependant"}]}],"learning_rank":194},
{"lemma":"deadline","class":"noun","kind":"word","register":"professional","level":"B1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈdedˌlaɪn","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈdedˌlaɪn","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":5871,"per_million":13.18}],"senses":[{"translation":"date limite","alternatives":["échéance"],"definition":"the time by which something must be finished","explanation":"Le dernier moment pour rendre un travail ou terminer une tâche.","usage":"the deadline for + nom.","grammar":"Pluriel : deadlines.","mistakes":null,"regions":[],"examples":[{"en":"The deadline for this project is Friday.","fr":"La date limite de ce projet est vendredi."}],"associations":[{"kind":"collocation","en":"meet a deadline","fr":"respecter un délai"},{"kind":"collocation","en":"miss a deadline","fr":"dépasser un délai"}]}],"learning_rank":195},
{"lemma":"thorough","class":"adjective","kind":"word","register":"neutral","level":"B1","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈθʌrə","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈθɜːroʊ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":7512,"per_million":9.33}],"senses":[{"translation":"approfondi","alternatives":["minutieux"],"definition":"done completely, with great attention to detail","explanation":"Pour un travail ou un examen qui n'oublie rien, ou une personne méticuleuse.","usage":"Avant le nom, ou après « be ». Adverbe : thoroughly.","grammar":null,"mistakes":"Ne confonds pas avec « through » (à travers) ni « though » (pourtant).","regions":[],"examples":[{"en":"The doctor did a thorough examination.","fr":"Le médecin a fait un examen approfondi."}],"associations":[{"kind":"collocation","en":"a thorough understanding","fr":"une compréhension approfondie"}]}],"learning_rank":196},
{"lemma":"find out","class":"verb","kind":"phrasal_verb","register":"neutral","level":"B1","level_source":"redaction","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"faɪnd aʊt","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"faɪnd aʊt","spelling":null,"source":"cmudict"}],"frequencies":[],"senses":[{"translation":"découvrir","alternatives":["se renseigner"],"definition":"to get information about something","explanation":"Obtenir une information qu'on n'avait pas.","usage":"find out + nom, find out + about + sujet, find out + why ou how.","grammar":"Passé : found out.","mistakes":"Pour un objet perdu, on emploie « find » seul.","regions":[],"examples":[{"en":"I found out that he was married.","fr":"J'ai découvert qu'il était marié."}],"associations":[{"kind":"collocation","en":"find out the truth","fr":"découvrir la vérité"}]}],"learning_rank":197},
{"lemma":"give up","class":"verb","kind":"phrasal_verb","register":"neutral","level":"B1","level_source":"redaction","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ɡɪv ʌp","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ɡɪv ʌp","spelling":null,"source":"cmudict"}],"frequencies":[],"senses":[{"translation":"abandonner","alternatives":["arrêter"],"definition":"to stop trying, or to stop doing something you do often","explanation":"Renoncer à un effort, ou arrêter une habitude.","usage":"give up seul, give up + nom, ou give up + verbe en -ing.","grammar":"Passé : gave up. Séparable avec un nom ou un pronom : give it up.","mistakes":"On dit « give up smoking », pas « give up to smoke ».","regions":[],"examples":[{"en":"Don't give up!","fr":"N'abandonne pas !"}],"associations":[{"kind":"collocation","en":"give up smoking","fr":"arrêter de fumer"}]}],"learning_rank":198},
{"lemma":"look forward to","class":"verb","kind":"phrasal_verb","register":"neutral","level":"B1","level_source":"redaction","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"lʊk ˈfɔːwəd tuː","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"lʊk ˈfɔːrwərd tuː","spelling":null,"source":"cmudict"}],"frequencies":[],"senses":[{"translation":"avoir hâte de","alternatives":["attendre avec impatience"],"definition":"to feel happy about something that is going to happen","explanation":"Exprime le plaisir d'attendre un événement. Très courant à la fin d'un e-mail.","usage":"look forward to + nom ou verbe en -ing.","grammar":"Ici, « to » est une préposition : le verbe qui suit prend -ing.","mistakes":"On dit « I look forward to meeting you », pas « to meet you ».","regions":[],"examples":[{"en":"I'm looking forward to the holidays.","fr":"J'ai hâte d'être en vacances."}],"associations":[{"kind":"collocation","en":"look forward to hearing from you","fr":"dans l'attente de votre réponse"}]}],"learning_rank":199},
{"lemma":"by the way","class":"other","kind":"expression","register":"neutral","level":"B1","level_source":"redaction","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"baɪ ðə weɪ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"baɪ ðə weɪ","spelling":null,"source":"cmudict"}],"frequencies":[],"senses":[{"translation":"au fait","alternatives":["à propos"],"definition":"used to add a new subject to a conversation","explanation":"Change de sujet ou ajoute une information en passant.","usage":"En début de phrase, suivi d'une virgule. BTW dans les messages.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"By the way, did you call your mother?","fr":"Au fait, as-tu appelé ta mère ?"}],"associations":[{"kind":"collocation","en":"oh, by the way","fr":"ah, au fait"}]}],"learning_rank":200},
{"lemma":"never mind","class":"other","kind":"expression","register":"informal","level":"B1","level_source":"redaction","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈnevə maɪnd","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈnevər maɪnd","spelling":null,"source":"cmudict"}],"frequencies":[],"senses":[{"translation":"ce n'est pas grave","alternatives":["laisse tomber"],"definition":"used to tell someone not to worry, or that something is not important","explanation":"Rassure, ou met fin à une demande devenue inutile.","usage":"Seul, en réponse.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"Never mind, we'll take the next bus.","fr":"Ce n'est pas grave, on prendra le prochain bus."}],"associations":[{"kind":"collocation","en":"never mind that","fr":"oublie ça"}]}],"learning_rank":201},
{"lemma":"as soon as possible","class":"other","kind":"expression","register":"neutral","level":"B1","level_source":"redaction","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"æz suːn æz ˈpɒsɪbəl","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"æz suːn æz ˈpɑːsəbəl","spelling":null,"source":"cmudict"}],"frequencies":[],"senses":[{"translation":"dès que possible","alternatives":[],"definition":"at the earliest possible time","explanation":"Exprime l'urgence. Souvent abrégé en « ASAP » dans les e-mails.","usage":"En fin de phrase.","grammar":null,"mistakes":"Seul, l'ordre « Do it ASAP » peut sembler sec : ajoute « please ».","regions":[],"examples":[{"en":"Please call me as soon as possible.","fr":"Merci de m'appeler dès que possible."}],"associations":[{"kind":"collocation","en":"as soon as","fr":"dès que"}]}],"learning_rank":202},
{"lemma":"environment","class":"noun","kind":"word","register":"neutral","level":"B2","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ɪnˈvaɪrənmənt","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ɪnˈvaɪrənmənt","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":1424,"per_million":74.13}],"senses":[{"translation":"environnement","alternatives":[],"definition":"the natural world around us: land, water, air, plants and animals","explanation":"Avec « the », le mot désigne la nature à protéger.","usage":"the environment.","grammar":null,"mistakes":"Attention à l'orthographe : un « n » avant le « m ».","regions":[],"examples":[{"en":"We must protect the environment.","fr":"Nous devons protéger l'environnement."}],"associations":[{"kind":"collocation","en":"protect the environment","fr":"protéger l'environnement"}]},{"translation":"milieu","alternatives":["cadre"],"definition":"the conditions in which you live or work","explanation":"Les conditions qui entourent une personne.","usage":"a + adjectif + environment.","grammar":null,"mistakes":null,"regions":[],"examples":[{"en":"It's a friendly working environment.","fr":"C'est un cadre de travail agréable."}],"associations":[{"kind":"collocation","en":"working environment","fr":"cadre de travail"}]}],"learning_rank":203},
{"lemma":"colleague","class":"noun","kind":"word","register":"professional","level":"B2","level_source":"cefr-j","categories":[],"pronunciations":[{"accent":"en-GB","ipa":"ˈkɒliːɡ","spelling":null,"source":"britfone"},{"accent":"en-US","ipa":"ˈkɑːliɡ","spelling":null,"source":"cmudict"}],"frequencies":[{"source":"wordfreq","rank":7323,"per_million":9.55}],"senses":[{"translation":"collègue","alternatives":[],"definition":"a person you work with","explanation":"Une personne qui travaille au même endroit ou dans le même métier.","usage":"a colleague of mine : un de mes collègues.","grammar":"Pluriel : colleagues.","mistakes":null,"regions":[],"examples":[{"en":"I had lunch with my colleagues.","fr":"J'ai déjeuné avec mes collègues."}],"associations":[{"kind":"collocation","en":"a former colleague","fr":"un ancien collègue"},{"kind":"synonym","en":"co-worker","fr":"collègue"}]}],"learning_rank":204}
]$contenu$::jsonb
);
select private.import_placement_questions($contenu$[
{"id":"6bc73308-b2ce-8cc6-a4e3-cab6d6418e9b","skill":"vocabulary","level":"A1","prompt":{"topic":"Vie quotidienne","instruction":"Choisis la bonne traduction.","text":null,"question":"bread","options":["lait","pain","beurre","fromage"]},"correct":1},
{"id":"5e8090a3-2074-8b3c-a14a-8dca1291db30","skill":"vocabulary","level":"A1","prompt":{"topic":"Vie quotidienne","instruction":"Choisis la bonne traduction.","text":null,"question":"acheter","options":["to build","to bring","to sell","to buy"]},"correct":3},
{"id":"a6640de7-9c0c-859a-a2ed-b9994d1bca45","skill":"vocabulary","level":"A1","prompt":{"topic":"Famille","instruction":"Complète la phrase.","text":null,"question":"My mother's sister is my ___.","options":["daughter","aunt","uncle","cousin"]},"correct":1},
{"id":"417d0ed7-1096-80b9-a52a-820c2e5539bb","skill":"vocabulary","level":"A1","prompt":{"topic":"Vie quotidienne","instruction":"Complète la phrase.","text":null,"question":"It's raining. Take your ___.","options":["pillow","umbrella","spoon","sunglasses"]},"correct":1},
{"id":"9d091fa4-7896-8829-a9c7-d15982ab5e25","skill":"vocabulary","level":"A1","prompt":{"topic":"Contraires","instruction":"Quel est le contraire de ce mot ?","text":null,"question":"cheap","options":["small","slow","dirty","expensive"]},"correct":3},
{"id":"22c320e1-a958-8eb8-a319-6011a925d155","skill":"vocabulary","level":"A2","prompt":{"topic":"Voyage","instruction":"Choisis la bonne traduction.","text":null,"question":"luggage","options":["bagages","billet","langage","retard"]},"correct":0},
{"id":"38e88aeb-2be9-8528-ae92-76cbfe0bf422","skill":"vocabulary","level":"A2","prompt":{"topic":"Vie quotidienne","instruction":"Complète la phrase.","text":null,"question":"I need to ___ some money from my friend. I'll give it back tomorrow.","options":["spend","earn","borrow","lend"]},"correct":2},
{"id":"35bf8e71-9a82-8f2d-ab5c-d1ae3dad1ab4","skill":"vocabulary","level":"A2","prompt":{"topic":"Santé","instruction":"Choisis la bonne définition.","text":null,"question":"healthy","options":["having a lot of money","strong and not ill","feeling very tired","unable to hear"]},"correct":1},
{"id":"74299cca-54c6-844e-ae8f-33d0c1fbee5e","skill":"vocabulary","level":"A2","prompt":{"topic":"Voyage","instruction":"Complète la phrase.","text":null,"question":"Our flight was ___ because of the storm, so we waited five hours.","options":["arrived","borrowed","delayed","crowded"]},"correct":2},
{"id":"ee0151cb-4bfc-87a5-af34-ee77420d3014","skill":"vocabulary","level":"A2","prompt":{"topic":"Phrasal verbs","instruction":"Complète la phrase.","text":null,"question":"It's dark in here. Can you turn ___ the light?","options":["on","up to","over","into"]},"correct":0},
{"id":"6d8ef4e1-88e5-8986-aa5f-5b5cb9f22666","skill":"vocabulary","level":"B1","prompt":{"topic":"Faux amis","instruction":"Choisis la bonne traduction.","text":null,"question":"actually","options":["actuellement","activement","bientôt","en fait"]},"correct":3},
{"id":"9d7b3bf6-8483-8f11-a275-db79b5898e69","skill":"vocabulary","level":"B1","prompt":{"topic":"Travail","instruction":"Choisis la bonne définition.","text":null,"question":"deadline","options":["a road that has no exit","the first day of a project","a person who has lost their job","the time by which something must be finished"]},"correct":3},
{"id":"68f0d1b8-3f7f-8adb-a449-098da22c7b84","skill":"vocabulary","level":"B1","prompt":{"topic":"Phrasal verbs","instruction":"Complète la phrase.","text":null,"question":"He ___ smoking last year, and he feels much better now.","options":["gave away","gave up","grew up","got up"]},"correct":1},
{"id":"47d08413-8bc8-8174-a413-cdbb9926f349","skill":"vocabulary","level":"B1","prompt":{"topic":"Travail","instruction":"Complète la phrase.","text":null,"question":"She has a lot of ___ in sales: she has worked in this field for ten years.","options":["experience","advertisement","experiment","opportunity"]},"correct":0},
{"id":"0dc58d8c-7304-80d4-a84f-82299791706a","skill":"vocabulary","level":"B1","prompt":{"topic":"Personnalité","instruction":"Choisis la bonne définition.","text":null,"question":"reliable","options":["difficult to find","easy to break","that you can trust","related by blood"]},"correct":2},
{"id":"86bccf8b-b6a7-8055-a30b-ee55d186418e","skill":"vocabulary","level":"B2","prompt":{"topic":"Faux amis","instruction":"Choisis la bonne traduction.","text":null,"question":"eventually","options":["rarement","éventuellement","également","finalement"]},"correct":3},
{"id":"3dce58f8-0339-89f3-a765-a124fa8f8ab3","skill":"vocabulary","level":"B2","prompt":{"topic":"Travail","instruction":"Complète la phrase.","text":null,"question":"The company had to ___ fifty workers because of falling sales.","options":["lay off","look into","put up","take on"]},"correct":0},
{"id":"aa83dc49-1c08-8695-aa4a-88f32bfbec0d","skill":"vocabulary","level":"B2","prompt":{"topic":"Idées abstraites","instruction":"Choisis la bonne définition.","text":null,"question":"reluctant","options":["able to speak clearly","not willing to do something","very excited about something","easily made angry"]},"correct":1},
{"id":"27151252-84f5-835f-a571-f6f0061b7627","skill":"vocabulary","level":"B2","prompt":{"topic":"Collocations","instruction":"Complète la phrase.","text":null,"question":"We need to ___ this problem before it gets worse.","options":["attend","remind","address","commit"]},"correct":2},
{"id":"68f2e9bc-4502-8978-a004-052e7cd0bb36","skill":"vocabulary","level":"B2","prompt":{"topic":"Idées abstraites","instruction":"Choisis la bonne définition.","text":null,"question":"widespread","options":["very long and thin","open for business all day","talked about in secret","existing in many places or among many people"]},"correct":3},
{"id":"6d0539ae-2194-831d-af3e-6a6cb7dbf16b","skill":"vocabulary","level":"C1","prompt":{"topic":"Nuances","instruction":"Choisis la bonne définition.","text":null,"question":"to undermine","options":["to pay less than expected","to make something gradually weaker","to work below the ground","to explain in simple words"]},"correct":1},
{"id":"d3d18034-7869-885e-ac75-b3626c7b7be7","skill":"vocabulary","level":"C1","prompt":{"topic":"Expressions idiomatiques","instruction":"Que veut dire cette expression ?","text":null,"question":"to cut corners","options":["to take a shorter road","to divide a cost equally","to end a friendship suddenly","to do something quickly and badly to save time or money"]},"correct":3},
{"id":"e65a5525-6f9f-8a66-ae5d-35b25a7c9b2f","skill":"vocabulary","level":"C1","prompt":{"topic":"Nuances","instruction":"Complète la phrase.","text":null,"question":"Her argument was so ___ that nobody could find a weakness in it.","options":["complacent","compulsive","compelling","compliant"]},"correct":2},
{"id":"d78b226f-39e3-8221-abb9-cfe0d8a63f09","skill":"vocabulary","level":"C1","prompt":{"topic":"Nuances","instruction":"Choisis la bonne définition.","text":null,"question":"meticulous","options":["very careful about small details","likely to change suddenly","extremely small","based on guesses"]},"correct":0},
{"id":"a34f97f9-2f70-8330-ac23-67269a4f3d50","skill":"vocabulary","level":"C1","prompt":{"topic":"Collocations","instruction":"Complète la phrase.","text":null,"question":"The new evidence ___ doubt on his version of events.","options":["drops","puts","gives","casts"]},"correct":3},
{"id":"ff06ca7f-7964-8dea-aab6-b8efb9b243ec","skill":"grammar","level":"A1","prompt":{"topic":"Verbe « be »","instruction":"Complète la phrase.","text":null,"question":"They ___ from Spain.","options":["is","am","be","are"]},"correct":3},
{"id":"a1ede263-5416-855b-a95a-42f1d95a7662","skill":"grammar","level":"A1","prompt":{"topic":"Present Simple","instruction":"Complète la phrase.","text":null,"question":"My brother ___ in a hospital.","options":["works","work","is work","working"]},"correct":0},
{"id":"feee4fec-5c79-85d5-a7b0-f92102cbf8c5","skill":"grammar","level":"A1","prompt":{"topic":"Articles","instruction":"Complète la phrase.","text":null,"question":"She is ___ engineer.","options":["the","a","an","(rien)"]},"correct":2},
{"id":"ef86a269-b04d-8d02-a896-029a71af8a1d","skill":"grammar","level":"A1","prompt":{"topic":"Construction des phrases","instruction":"Quelle phrase est correcte ?","text":null,"question":"Tu veux demander à quelqu'un s'il aime le café.","options":["Are you like coffee?","You do like coffee?","Like you coffee?","Do you like coffee?"]},"correct":3},
{"id":"6a5aa5b6-e58f-8f6f-abcd-c708266ff223","skill":"grammar","level":"A1","prompt":{"topic":"Prépositions","instruction":"Complète la phrase.","text":null,"question":"The meeting is ___ Monday.","options":["on","to","in","at"]},"correct":0},
{"id":"5525aeb3-3588-8c2a-ad25-a61bf35027a2","skill":"grammar","level":"A2","prompt":{"topic":"Past Simple","instruction":"Complète la phrase.","text":null,"question":"Yesterday we ___ to the beach.","options":["were go","have gone","go","went"]},"correct":3},
{"id":"8568a3de-247b-8efb-a2a4-9f37d0fa9983","skill":"grammar","level":"A2","prompt":{"topic":"Present Continuous","instruction":"Complète la phrase.","text":null,"question":"Be quiet, please. The baby ___.","options":["sleep","sleeps","slept","is sleeping"]},"correct":3},
{"id":"62b536cf-11c7-85e9-afdc-cb377941eed3","skill":"grammar","level":"A2","prompt":{"topic":"Comparatifs","instruction":"Complète la phrase.","text":null,"question":"This hotel is ___ than the other one.","options":["cheapest","cheaper","as cheap","more cheap"]},"correct":1},
{"id":"f3005c4c-e5a9-80a6-a830-482eeb519aa0","skill":"grammar","level":"A2","prompt":{"topic":"Quantités","instruction":"Complète la phrase.","text":null,"question":"How ___ money do you have?","options":["few","much","many","lot"]},"correct":1},
{"id":"74ac26d3-2dd9-8efd-a2ab-f60e09eb9c17","skill":"grammar","level":"A2","prompt":{"topic":"Futur","instruction":"Complète la phrase.","text":null,"question":"Look at those black clouds! It ___ rain.","options":["goes to","is going to","is","has to be"]},"correct":1},
{"id":"b28c1d2f-1458-8e8b-a423-19794d15949f","skill":"grammar","level":"B1","prompt":{"topic":"Present Perfect","instruction":"Complète la phrase.","text":null,"question":"I ___ in this flat since 2019.","options":["live","lived","have lived","am living"]},"correct":2},
{"id":"38de2a90-0ab2-8966-a8c1-bfc1b42a386c","skill":"grammar","level":"B1","prompt":{"topic":"Conditionnels","instruction":"Complète la phrase.","text":null,"question":"If it ___ tomorrow, we will stay at home.","options":["will rain","would rain","rained","rains"]},"correct":3},
{"id":"3783f033-f932-8078-a315-544dacfbab3d","skill":"grammar","level":"B1","prompt":{"topic":"Questions indirectes","instruction":"Quelle phrase est correcte ?","text":null,"question":"Tu demandes ton chemin poliment.","options":["Could you tell me where does the station be?","Could you tell me where the station is?","Could you tell me where is the station?","Could you tell me the station where is?"]},"correct":1},
{"id":"01efb8a3-7c26-81ed-ae05-5f5f318cc795","skill":"grammar","level":"B1","prompt":{"topic":"Verbe en -ing","instruction":"Complète la phrase.","text":null,"question":"I'm looking forward to ___ you.","options":["seeing","see","saw","be seeing"]},"correct":0},
{"id":"4e3cb20e-3402-8713-afce-f151f77ac0f8","skill":"grammar","level":"B1","prompt":{"topic":"Voix passive","instruction":"Complète la phrase.","text":null,"question":"This bridge ___ in 1932.","options":["built","was built","has built","was building"]},"correct":1},
{"id":"97362dc4-5890-8d96-a640-12dbced46129","skill":"grammar","level":"B2","prompt":{"topic":"Conditionnels","instruction":"Complète la phrase.","text":null,"question":"If I had known about the traffic, I ___ earlier.","options":["had left","would leave","will have left","would have left"]},"correct":3},
{"id":"323e544b-9d89-85fb-a79f-59de8cc637ea","skill":"grammar","level":"B2","prompt":{"topic":"Discours indirect","instruction":"Complète la phrase.","text":null,"question":"She said she ___ the report the day before.","options":["would finish","has finished","finishes","had finished"]},"correct":3},
{"id":"f2f7b15f-5231-8017-a40b-c026ba81fa81","skill":"grammar","level":"B2","prompt":{"topic":"Modaux","instruction":"Complète la phrase.","text":null,"question":"Nobody answered the door. They ___ out.","options":["must have gone","must go","can have gone","should go"]},"correct":0},
{"id":"e6545878-7f03-8500-acc3-87dfc5a9c216","skill":"grammar","level":"B2","prompt":{"topic":"Propositions relatives","instruction":"Complète la phrase.","text":null,"question":"The woman ___ car was stolen called the police.","options":["whose","whom","who","which"]},"correct":0},
{"id":"2cb39997-a270-84c6-ae91-f7a66b15f028","skill":"grammar","level":"B2","prompt":{"topic":"Structures verbales","instruction":"Complète la phrase.","text":null,"question":"I'd rather you ___ anyone about this.","options":["don't tell","not tell","didn't tell","won't tell"]},"correct":2},
{"id":"4c130f71-794f-8876-afca-1f40b67479eb","skill":"grammar","level":"C1","prompt":{"topic":"Inversion","instruction":"Complète la phrase.","text":null,"question":"Not only ___ late, but he also forgot the documents.","options":["did he arrive","he did arrive","he arrived","has arrived he"]},"correct":0},
{"id":"9c8eb1d3-ecd9-8c89-a855-a887a5773454","skill":"grammar","level":"C1","prompt":{"topic":"Conditionnels","instruction":"Complète la phrase.","text":null,"question":"___ you need any further help, please contact our team.","options":["Should","Would","Unless","Had"]},"correct":0},
{"id":"6c87f4fe-46a2-83a9-a715-82bb3128d6cb","skill":"grammar","level":"C1","prompt":{"topic":"Subjonctif","instruction":"Complète la phrase.","text":null,"question":"The committee recommended that the rule ___ abolished.","options":["is","be","was being","has been"]},"correct":1},
{"id":"b7018ed9-f613-8f72-af38-5980fddc6db4","skill":"grammar","level":"C1","prompt":{"topic":"Participes","instruction":"Complète la phrase.","text":null,"question":"___ the film twice before, she knew exactly how it would end.","options":["Seen","To see","Being seen","Having seen"]},"correct":3},
{"id":"1f00b482-ac79-8038-a62f-07c59faf9059","skill":"grammar","level":"C1","prompt":{"topic":"Inversion","instruction":"Complète la phrase.","text":null,"question":"Hardly ___ sat down when the phone rang.","options":["have I","did I","had I","I had"]},"correct":2},
{"id":"9e4852fc-eb5a-84cd-ad97-33723a3506d9","skill":"reading","level":"A1","prompt":{"topic":"Message","instruction":"Lis le message et réponds.","text":"Hi Tom! I'm at the supermarket. We have eggs and milk, but we don't have any bread. Can you buy some on your way home? Thanks, Lucy","question":"What does Lucy want Tom to buy?","options":["Eggs","Bread","Nothing","Milk"]},"correct":1},
{"id":"b7de6b8b-0e80-898d-a2ab-03fc0d0c1ecc","skill":"reading","level":"A1","prompt":{"topic":"Panneau","instruction":"Lis le panneau et réponds.","text":"CITY LIBRARY. Open Tuesday to Saturday, 9 am to 6 pm. Closed on Sundays and Mondays.","question":"When can you visit the library?","options":["On Saturday morning","On Monday morning","On Friday at 8 pm","On Sunday afternoon"]},"correct":0},
{"id":"37024dad-6269-8be5-a8f2-84eb256c8f59","skill":"reading","level":"A1","prompt":{"topic":"Présentation","instruction":"Lis le texte et réponds.","text":"My name is Ana. I live in Porto with my husband and our two sons. I work in a school. I don't drive, so I go to work by bus.","question":"How does Ana go to work?","options":["On foot","By car","By bus","By train"]},"correct":2},
{"id":"aa18d76d-738c-85c3-ac0a-f42f22e05db2","skill":"reading","level":"A2","prompt":{"topic":"E-mail","instruction":"Lis l'e-mail et réponds.","text":"Dear Mr Hill, Thank you for your booking. Your room will be ready from 3 pm on Friday. If you arrive earlier, you can leave your bags at reception. Breakfast is not included, but you can add it for 12 dollars a day.","question":"What can guests do if they arrive before 3 pm?","options":["Have a free breakfast","Go to their room","Cancel their booking","Leave their bags at the hotel"]},"correct":3},
{"id":"bcb25069-d64e-8439-a3af-dbf8390ddb74","skill":"reading","level":"A2","prompt":{"topic":"Récit","instruction":"Lis le texte et réponds.","text":"Last summer, Ben wanted to learn to surf. On the first day he fell many times and nearly stopped. His teacher told him to try once more, and he finally stood up for a few seconds. He now surfs every weekend.","question":"What happened on Ben's first day?","options":["He stood up after falling many times","He surfed easily","He stopped and never tried again","He taught someone to surf"]},"correct":0},
{"id":"e5faf30f-b991-8735-acb1-7fb9393d5faa","skill":"reading","level":"A2","prompt":{"topic":"Annonce","instruction":"Lis l'annonce et réponds.","text":"Waiter wanted for a busy café near the station. Weekend work only. No experience needed, as we will train you. You must speak good English. Please come in and speak to Maria.","question":"Who can apply for this job?","options":["Someone who speaks no English","Only people who have worked in a café","Someone who has never worked as a waiter","Someone who is only free during the week"]},"correct":2},
{"id":"757a9542-ccd8-8874-a4fb-a79610e85b19","skill":"reading","level":"B1","prompt":{"topic":"Article","instruction":"Lis le texte et réponds.","text":"Many people believe they need eight glasses of water a day. In fact, there is little evidence for this rule. How much you need depends on your size, your activity and the weather, and part of it comes from food. For most healthy adults, drinking when they feel thirsty is enough.","question":"What is the writer's main point?","options":["Everyone should drink eight glasses a day","There is no fixed amount of water that suits everyone","Feeling thirsty is a sign of illness","Food does not contain any water"]},"correct":1},
{"id":"ce44471c-78b4-884f-a375-4febc8f5db36","skill":"reading","level":"B1","prompt":{"topic":"Témoignage","instruction":"Lis le texte et réponds.","text":"When I moved to Melbourne, I expected the language to be my biggest problem. It wasn't. My colleagues spoke slowly and were patient with me. What I found hard was the evenings, when I had nobody to call. Things changed when I joined a football team.","question":"What was the most difficult thing for the writer?","options":["Understanding colleagues","Finding a job","Being lonely after work","Playing football"]},"correct":2},
{"id":"89125d6d-9439-8545-a684-cffa58d9599e","skill":"reading","level":"B1","prompt":{"topic":"Travail","instruction":"Lis le message et réponds.","text":"Hi all, the client has asked for a few changes, so we won't be able to send the final version on Thursday as planned. I've spoken to them and they are happy to wait until Monday. Please finish your parts by Friday noon so that I can check everything over the weekend.","question":"When will the client receive the final version?","options":["On Saturday","On Thursday","On Friday","On Monday"]},"correct":3},
{"id":"567679a2-c339-8d31-a35c-abf86cc768d5","skill":"reading","level":"B2","prompt":{"topic":"Article","instruction":"Lis le texte et réponds.","text":"Supporters of the four-day week often point to trials in which output remained stable. Critics reply that the companies taking part had volunteered, and were therefore likely to be the ones best suited to it. Until a wider range of firms is studied, they argue, the results should be treated with caution.","question":"Why do critics question the trials?","options":["The companies involved may not be typical","Too many different firms were studied","The companies were forced to take part","Output fell in most of the companies"]},"correct":0},
{"id":"d2c39197-60d8-8ce5-af75-56ec886388db","skill":"reading","level":"B2","prompt":{"topic":"Critique","instruction":"Lis le texte et réponds.","text":"The novel takes its time. For the first hundred pages almost nothing happens, and some readers will no doubt give up. That would be a pity, because the quiet opening is what gives the ending its force. I closed the book wanting to start it again.","question":"What does the reviewer think of the slow beginning?","options":["It is a serious mistake","It is the best part of the book","It should have been longer","It is necessary for the ending to work"]},"correct":3},
{"id":"337b9efa-94a7-8c6f-aa5f-4b8f2927d13d","skill":"reading","level":"B2","prompt":{"topic":"Société","instruction":"Lis le texte et réponds.","text":"Cities that build new roads to reduce traffic are frequently disappointed. Extra space makes driving more attractive, which encourages people who used to take the train, or to stay at home, to get into their cars. Within a few years, the new road is as busy as the old one.","question":"According to the text, why do new roads fail to reduce traffic?","options":["They replace railway lines","They take too long to build","They lead more people to drive","They are badly designed"]},"correct":2},
{"id":"e099ede2-bb15-8900-a984-a1d72c14259d","skill":"reading","level":"C1","prompt":{"topic":"Essai","instruction":"Lis le texte et réponds.","text":"It is tempting to see the archive as a neutral store of facts. Yet every archive is the outcome of decisions about what deserved to be kept, and by whom. Its silences are therefore as telling as its documents, provided that one is prepared to ask who was in a position to create them.","question":"What does the writer suggest about archives?","options":["They should be kept silent and private","They are the most objective source of history","They contain too many documents to be useful","What is missing from them can also be informative"]},"correct":3},
{"id":"83ec6843-8c1e-83e1-ac13-5715099acbd2","skill":"reading","level":"C1","prompt":{"topic":"Opinion","instruction":"Lis le texte et réponds.","text":"The minister's apology was, on the face of it, unreserved. Look closer, though, and the regret is directed at the distress that people felt rather than at anything the department did. It is a familiar manoeuvre, and one that rarely survives a second reading.","question":"What is the writer's view of the apology?","options":["It is sincere and complete","It was made too late","It is difficult to understand","It avoids admitting responsibility"]},"correct":3},
{"id":"3e48c0e4-4394-8105-a0ef-91ca4004b682","skill":"reading","level":"C1","prompt":{"topic":"Science","instruction":"Lis le texte et réponds.","text":"That the drug outperformed the placebo is not in dispute. What is less clear is whether an improvement of two points on a hundred-point scale would be noticed by a single patient. Statistical significance, in other words, has been allowed to stand in for the question that matters.","question":"What is the writer's criticism?","options":["The drug worked less well than the placebo","The measured effect may be too small to matter to patients","The study did not include enough patients","The results were not statistically significant"]},"correct":1}
]$contenu$::jsonb);
select private.import_grammar(
  $contenu$[
{"slug":"present-simple","topic":"tense","level":"A1","title_fr":"Le présent simple","title_en":"Present simple","position":1,"content":{"section":"tenses","explanation_fr":"On l'emploie pour une habitude, une vérité générale ou un état. Le verbe reste à sa forme de base, sauf avec he, she et it, où il prend un -s.","explanation_en":"Use it for habits, facts and things that are always true.","affirmative":[{"text":"I / you / we / they + verbe","example":"They live in Perth."},{"text":"he / she / it + verbe + s","example":"She works in a café."}],"negative":[{"text":"sujet + don't / doesn't + verbe","example":"He doesn't eat meat."}],"question":[{"text":"Do / Does + sujet + verbe ?","example":"Do you speak French?"}],"uses":[{"text":"Une habitude","example":"I get up at seven every day."},{"text":"Une vérité générale","example":"Water boils at 100 degrees."},{"text":"Un goût, une opinion ou un état","example":"She likes this song."}],"rules":[],"markers":["always","usually","often","sometimes","never","every day","on Mondays"],"examples":[{"en":"My brother plays football on Sundays.","fr":"Mon frère joue au football le dimanche."},{"en":"We don't work at the weekend.","fr":"On ne travaille pas le week-end."},{"en":"Does this bus go to the beach?","fr":"Est-ce que ce bus va à la plage ?"}],"mistakes":[{"wrong":"She work here.","right":"She works here.","why":"Avec he, she et it, le verbe prend un -s."},{"wrong":"He doesn't likes tea.","right":"He doesn't like tea.","why":"Le -s est déjà dans doesn't."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"My sister, c'est she : le verbe prend un -s.","id":"f5aba33d-423a-87dc-adb1-eccb78b5bec1","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"My sister ___ in a hospital.","options":["working","works","work"]},"answers":["works"]},{"position":2,"difficulty":1,"explanation":"Avec I, la négation se fait avec don't.","id":"a10f883b-8039-8cc8-a2c4-45e6144cede6","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"I ___ like coffee.","options":["doesn't","am not","don't"]},"answers":["don't"]},{"position":3,"difficulty":1,"explanation":"Une question au présent simple commence par Do avec you.","id":"b3ce2d43-e1ae-8b85-aa1d-ff5e22cc68e2","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"___ you live near here?","options":["Do","Are","Does"]},"answers":["Do"]},{"position":4,"difficulty":2,"explanation":"Après -ch, -sh, -s, -x et -o, on ajoute -es.","id":"da47e4ff-76dc-8f7f-ab7b-7a24b9b1ec3a","type":"write","prompt":{"instruction":"Mets le verbe à la bonne forme.","question":"He ___ (watch) TV every evening.","options":[]},"answers":["watches"]},{"position":5,"difficulty":2,"explanation":"Avec she : doesn't, puis le verbe sans -s.","id":"029668e0-cbfd-815b-a2c9-3622ffc81daa","type":"write","prompt":{"instruction":"Mets le verbe à la forme négative.","question":"She ___ (not / drive) to work. She takes the train.","options":[]},"answers":["doesn't drive","does not drive"]},{"position":6,"difficulty":2,"explanation":"Mot interrogatif, puis does, puis le sujet, puis le verbe sans -s.","id":"b0b0bd29-2b57-824d-a5ab-5cd34d064133","type":"order","prompt":{"instruction":"Remets les mots dans l'ordre.","question":null,"options":["does","friend","where","your","live"],"end":"?"},"answers":["where does your friend live?"]},{"position":7,"difficulty":3,"explanation":"Never se place juste avant le verbe.","id":"dd56b81b-ad34-86ae-a18d-7856ed0df03b","type":"order","prompt":{"instruction":"Remets les mots dans l'ordre.","question":null,"options":["never","drinks","in","the","evening","he","coffee"],"end":"."},"answers":["he never drinks coffee in the evening.","in the evening he never drinks coffee"]},{"position":8,"difficulty":3,"explanation":"Une consonne suivie de -y donne -ies : study, studies.","id":"4de06d2f-5f32-80ff-a59c-0d57843db247","type":"write","prompt":{"instruction":"Mets le verbe à la bonne forme.","question":"My son ___ (study) maths at university.","options":[]},"answers":["studies"]}]},
{"slug":"present-continuous","topic":"tense","level":"A1","title_fr":"Le présent continu","title_en":"Present continuous","position":2,"content":{"section":"tenses","explanation_fr":"On l'emploie pour une action en train de se passer, ou pour une situation temporaire. Il se forme avec be au présent et le verbe en -ing.","explanation_en":"Use it for something that is happening now, or for a temporary situation.","affirmative":[{"text":"am / is / are + verbe en -ing","example":"I'm cooking dinner."}],"negative":[{"text":"am / is / are + not + verbe en -ing","example":"She isn't working today."}],"question":[{"text":"Am / Is / Are + sujet + verbe en -ing ?","example":"Are you listening?"}],"uses":[{"text":"Une action en cours","example":"Look! It's raining."},{"text":"Une situation temporaire","example":"He's staying with friends this week."},{"text":"Un projet déjà organisé","example":"We're flying to Sydney tomorrow."}],"rules":[],"markers":["now","right now","at the moment","today","this week","Look!","Listen!"],"examples":[{"en":"The children are playing outside.","fr":"Les enfants jouent dehors."},{"en":"I'm not using the computer.","fr":"Je ne me sers pas de l'ordinateur."},{"en":"What are you doing?","fr":"Qu'est-ce que tu fais ?"}],"mistakes":[{"wrong":"I working now.","right":"I'm working now.","why":"Il faut toujours be avant le verbe en -ing."},{"wrong":"I'm knowing the answer.","right":"I know the answer.","why":"Know, like, want ou need décrivent un état : on les met au présent simple."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"L'action a lieu maintenant : is + verbe en -ing.","id":"d3e4eff7-1e0e-8d9e-a853-06f2c80caea0","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"Be quiet! The baby ___.","options":["sleeps","sleeping","is sleeping"]},"answers":["is sleeping"]},{"position":2,"difficulty":1,"explanation":"Avec you, be devient are.","id":"20b47d27-f243-87fc-a538-8bc96242ed03","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"What ___ you doing at the moment?","options":["do","are","is"]},"answers":["are"]},{"position":3,"difficulty":1,"explanation":"Usually annonce une habitude, today une exception temporaire.","id":"388ab493-0787-8935-abac-383e0497cd87","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"I usually walk to work, but today I ___ the bus.","options":["takes","am taking","take"]},"answers":["am taking"]},{"position":4,"difficulty":2,"explanation":"Swim double son m devant -ing : swimming.","id":"bd00d15f-c7c4-899b-a8ea-2fbb2308dab3","type":"write","prompt":{"instruction":"Mets le verbe au présent continu.","question":"They ___ (swim) in the pool.","options":[]},"answers":["are swimming","they're swimming","they are swimming"]},{"position":5,"difficulty":2,"explanation":"Is + not, puis le verbe en -ing.","id":"48c1f1bb-c3c8-84ee-ae68-406dca9a04fa","type":"write","prompt":{"instruction":"Mets le verbe à la forme négative.","question":"He ___ (not / listen) to me.","options":[]},"answers":["isn't listening","is not listening"]},{"position":6,"difficulty":2,"explanation":"Dans une question, be passe devant le sujet.","id":"a85e427c-b66c-844c-ad7f-f7be99c3da6c","type":"order","prompt":{"instruction":"Remets les mots dans l'ordre.","question":null,"options":["why","a","you","are","coat","wearing"],"end":"?"},"answers":["why are you wearing a coat?"]},{"position":7,"difficulty":3,"explanation":"Understand décrit un état, pas une action en cours : présent simple.","id":"d1a15cb3-3df1-8a29-a16e-8ec4158488a9","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"I ___ what you mean.","options":["understanding","understand","am understanding"]},"answers":["understand"]},{"position":8,"difficulty":3,"explanation":"Le -e final disparaît devant -ing : writing.","id":"7a3ff675-7397-84a2-a2e8-ed2812884028","type":"write","prompt":{"instruction":"Mets le verbe à la bonne forme.","question":"She ___ (write) an email at the moment.","options":[]},"answers":["is writing","she's writing"]}]},
{"slug":"past-simple","topic":"tense","level":"A1","title_fr":"Le prétérit","title_en":"Past simple","position":3,"content":{"section":"tenses","explanation_fr":"On l'emploie pour une action terminée, à un moment précis du passé. Les verbes réguliers prennent -ed ; les verbes irréguliers ont leur propre forme.","explanation_en":"Use it for finished actions at a specific time in the past.","affirmative":[{"text":"verbe + ed, ou forme irrégulière","example":"I visited Rome. We went by train."}],"negative":[{"text":"didn't + verbe","example":"She didn't call."}],"question":[{"text":"Did + sujet + verbe ?","example":"Did you sleep well?"}],"uses":[{"text":"Une action terminée","example":"He bought a car last month."},{"text":"Une suite d'actions","example":"I got up, had a shower and left."},{"text":"Une habitude passée","example":"We lived near the sea when I was a child."}],"rules":[],"markers":["yesterday","last night","last week","two days ago","in 2019","when I was a child"],"examples":[{"en":"I saw a kangaroo yesterday.","fr":"J'ai vu un kangourou hier."},{"en":"They didn't like the film.","fr":"Ils n'ont pas aimé le film."},{"en":"Where did you go last summer?","fr":"Où es-tu allé l'été dernier ?"}],"mistakes":[{"wrong":"Yesterday I go to the beach.","right":"Yesterday I went to the beach.","why":"Yesterday demande le prétérit."},{"wrong":"I didn't went out.","right":"I didn't go out.","why":"Après did et didn't, le verbe reste à sa forme de base."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"Last night est un moment précis et terminé : prétérit.","id":"c9dace36-ef07-89c6-ab41-b1daea4acad5","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"We ___ a good film last night.","options":["watch","have watched","watched"]},"answers":["watched"]},{"position":2,"difficulty":1,"explanation":"Une question au prétérit commence par Did.","id":"6f811f74-fd99-88fb-a182-674818c169de","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"___ you see Tom yesterday?","options":["Were","Do","Did"]},"answers":["Did"]},{"position":3,"difficulty":1,"explanation":"Be a deux formes au prétérit : was avec I, he, she et it, were avec les autres.","id":"8e96cb6e-68d1-8b72-acf1-4714187983c3","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"She ___ tired this morning.","options":["were","did","was"]},"answers":["was"]},{"position":4,"difficulty":2,"explanation":"Go est irrégulier : went.","id":"20f3598b-7fa3-8fb0-a460-5252159a656a","type":"write","prompt":{"instruction":"Mets le verbe au prétérit.","question":"I ___ (go) to bed early.","options":[]},"answers":["went"]},{"position":5,"difficulty":2,"explanation":"Didn't, puis le verbe à sa forme de base.","id":"b07690d3-cbb2-85c1-af64-8c32dd01a2eb","type":"write","prompt":{"instruction":"Mets le verbe à la forme négative du prétérit.","question":"He ___ (not / come) to the party.","options":[]},"answers":["didn't come","did not come"]},{"position":6,"difficulty":2,"explanation":"Stop double son p : stopped.","id":"093cc642-1b2a-8207-ad57-d6dba64cf98b","type":"write","prompt":{"instruction":"Mets le verbe au prétérit.","question":"The train ___ (stop) in every town.","options":[]},"answers":["stopped"]},{"position":7,"difficulty":3,"explanation":"Mot interrogatif, did, sujet, verbe à la forme de base.","id":"40516842-c2ad-8ba3-a7a8-eec934eefcc8","type":"order","prompt":{"instruction":"Remets les mots dans l'ordre.","question":null,"options":["did","you","time","arrive","what","yesterday"],"end":"?"},"answers":["what time did you arrive yesterday?"]},{"position":8,"difficulty":3,"explanation":"Ago situe l'action dans un passé terminé : prétérit, jamais present perfect.","id":"1e1581bc-7bef-8b4a-a8ed-b6791d04adc7","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"I ___ my keys two days ago.","options":["have lost","lost","lose"]},"answers":["lost"]}]},
{"slug":"present-perfect","topic":"tense","level":"A2","title_fr":"Le present perfect","title_en":"Present perfect","position":4,"content":{"section":"tenses","explanation_fr":"Il relie le passé au présent : une expérience, un résultat visible maintenant, ou une situation qui dure encore. Il se forme avec have ou has et le participe passé. Il ne s'emploie pas avec un moment terminé comme yesterday.","explanation_en":"Use it to connect the past with now: experiences, results, and things that are still true.","affirmative":[{"text":"have / has + participe passé","example":"I've finished my book."}],"negative":[{"text":"haven't / hasn't + participe passé","example":"She hasn't arrived yet."}],"question":[{"text":"Have / Has + sujet + participe passé ?","example":"Have you ever been to Japan?"}],"uses":[{"text":"Une expérience, sans dire quand","example":"I've tried surfing."},{"text":"Un résultat présent","example":"He's lost his keys, so he can't get in."},{"text":"Une situation qui dure encore","example":"We've lived here for five years."}],"rules":[],"markers":["ever","never","already","yet","just","for two years","since 2020","recently"],"examples":[{"en":"Have you eaten?","fr":"Est-ce que tu as mangé ?"},{"en":"I've known her since 2015.","fr":"Je la connais depuis 2015."},{"en":"They haven't decided yet.","fr":"Ils n'ont pas encore décidé."}],"mistakes":[{"wrong":"I have seen him yesterday.","right":"I saw him yesterday.","why":"Avec un moment terminé, on emploie le prétérit."},{"wrong":"I live here since 2020.","right":"I've lived here since 2020.","why":"« Depuis » avec une situation qui continue : present perfect."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"Avec she, l'auxiliaire est has.","id":"eb7ba069-a4a9-8b81-ac3d-d3cac3c7fb80","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"She ___ never eaten sushi.","options":["is","has","have"]},"answers":["has"]},{"position":2,"difficulty":1,"explanation":"La situation a commencé dans le passé et continue : present perfect.","id":"bc203092-2271-86cc-a1a1-6d6a31e62101","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"I ___ here for ten years, and I still love it.","options":["have lived","am living","live"]},"answers":["have lived"]},{"position":3,"difficulty":2,"explanation":"Since introduit un point de départ, for une durée.","id":"d231086a-9aa7-8e88-afa5-73b0d2d736a5","type":"choice","prompt":{"instruction":"Choisis for ou since.","question":"We've been friends ___ 2012.","options":["from","for","since"]},"answers":["since"]},{"position":4,"difficulty":2,"explanation":"Le résultat compte maintenant. Lose, lost, lost.","id":"88595d27-710c-8a8a-a41d-1ad61f60f96a","type":"write","prompt":{"instruction":"Mets le verbe au present perfect.","question":"I ___ (lose) my phone. Can I use yours?","options":[]},"answers":["have lost","I've lost","'ve lost","I have lost"]},{"position":5,"difficulty":2,"explanation":"Have, sujet, ever, puis le participe passé.","id":"2675114f-ae76-800e-afb8-948e13eff8ee","type":"order","prompt":{"instruction":"Remets les mots dans l'ordre.","question":null,"options":["ever","been","to","have","Australia","you"],"end":"?"},"answers":["have you ever been to Australia?"]},{"position":6,"difficulty":2,"explanation":"Last year est terminé : prétérit.","id":"9ab42252-ed0a-86e2-ad51-8123988bc2dd","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"He ___ to London last year.","options":["has gone","went","has been"]},"answers":["went"]},{"position":7,"difficulty":3,"explanation":"Haven't, puis le participe passé. Yet se place à la fin.","id":"77368e20-9bf5-8ea9-af0f-05ac466cf78c","type":"write","prompt":{"instruction":"Mets le verbe à la forme négative.","question":"They ___ (not / finish) yet.","options":[]},"answers":["haven't finished","have not finished"]},{"position":8,"difficulty":3,"explanation":"Gone : elle y est encore. Been voudrait dire qu'elle y est allée et qu'elle est revenue.","id":"4388df0a-c602-8195-a1d8-d40f50108fb0","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"Where's Anna? She's ___ to the shops. She'll be back soon.","options":["went","gone","been"]},"answers":["gone"]}]},
{"slug":"future","topic":"tense","level":"A2","title_fr":"Le futur avec will et going to","title_en":"Future: will and going to","position":5,"content":{"section":"tenses","explanation_fr":"Going to annonce une intention déjà décidée ou une prévision fondée sur un indice. Will sert à décider sur le moment, à promettre, à proposer ou à dire ce que l'on pense de l'avenir.","explanation_en":"Use going to for plans and will for quick decisions, promises and predictions.","affirmative":[{"text":"will + verbe","example":"I'll call you tonight."},{"text":"am / is / are going to + verbe","example":"We're going to buy a van."}],"negative":[{"text":"won't + verbe, ou be + not going to + verbe","example":"It won't take long."}],"question":[{"text":"Will + sujet + verbe ? ou Be + sujet + going to + verbe ?","example":"Are you going to stay?"}],"uses":[{"text":"Une intention déjà décidée","example":"I'm going to learn to surf."},{"text":"Une décision prise sur le moment","example":"I'm cold. I'll close the window."},{"text":"Une promesse ou une offre","example":"I'll help you."},{"text":"Une prévision fondée sur un indice","example":"Look at those clouds! It's going to rain."}],"rules":[],"markers":["tomorrow","next week","soon","later","tonight","in two days"],"examples":[{"en":"I think you'll love this city.","fr":"Je pense que tu vas adorer cette ville."},{"en":"She's going to start a new job in May.","fr":"Elle va commencer un nouveau travail en mai."},{"en":"Will you be at home tonight?","fr":"Tu seras à la maison ce soir ?"}],"mistakes":[{"wrong":"I will to call you.","right":"I will call you.","why":"Après will, le verbe n'a pas de to."},{"wrong":"When I will arrive, I'll text you.","right":"When I arrive, I'll text you.","why":"Après when, if ou as soon as, on met le présent."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"La décision est prise à l'instant : will.","id":"b018c7fb-cfb7-8b2c-a257-f9a96436bdaf","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"The phone's ringing. I ___ it!","options":["'m going to answer","'ll answer","answer"]},"answers":["'ll answer"]},{"position":2,"difficulty":1,"explanation":"Le projet est déjà décidé : going to.","id":"8fe1eaf6-45c5-88d1-a411-f143a5ab058a","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"We've already bought the tickets. We ___ visit Melbourne.","options":["will","are going to","go to"]},"answers":["are going to"]},{"position":3,"difficulty":1,"explanation":"Après will, le verbe est à sa forme de base, sans to.","id":"0fbd6ace-b79f-8dc3-a4ec-f3aa69a58b0f","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"She will ___ here at six.","options":["to be","be","is"]},"answers":["be"]},{"position":4,"difficulty":2,"explanation":"On voit le danger arriver : prévision fondée sur un indice.","id":"3ee74fb0-2dea-8ffd-aabb-0bc7aec16992","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"Be careful! You ___ fall!","options":["will to","go","are going to"]},"answers":["are going to"]},{"position":5,"difficulty":2,"explanation":"Will not se contracte en won't.","id":"58dc62c9-3c34-83fe-a357-ce865a0e8308","type":"write","prompt":{"instruction":"Mets le verbe à la forme négative avec will.","question":"Don't worry. I ___ (not / forget).","options":[]},"answers":["won't forget","will not forget"]},{"position":6,"difficulty":2,"explanation":"Be passe devant le sujet, puis going to et le verbe.","id":"b0f23728-193c-85a6-acd5-54cbae90b2a0","type":"order","prompt":{"instruction":"Remets les mots dans l'ordre.","question":null,"options":["tonight","you","what","going","are","do","to"],"end":"?"},"answers":["what are you going to do tonight?"]},{"position":7,"difficulty":3,"explanation":"Après when, on emploie le présent pour parler du futur.","id":"7af93423-7b41-82f6-a8b7-ce747cd00209","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"I'll call you when I ___ home.","options":["will get","get","got"]},"answers":["get"]},{"position":8,"difficulty":3,"explanation":"Is going to, puis le verbe à sa forme de base.","id":"96cc2b81-184b-8b71-a9cf-6affb4fd834f","type":"write","prompt":{"instruction":"Mets le verbe à la bonne forme avec going to.","question":"He ___ (sell) his car next month.","options":[]},"answers":["is going to sell","he's going to sell","'s going to sell"]}]},
{"slug":"subject-pronouns","topic":"structure","level":"A1","title_fr":"Les pronoms personnels","title_en":"Personal pronouns","position":101,"content":{"section":"beginner","explanation_fr":"Un pronom sujet se place avant le verbe, un pronom complément après le verbe ou une préposition. En anglais, une phrase a toujours un sujet, et on dit it pour les choses.","explanation_en":"Use I, he or they before the verb, and me, him or them after it.","affirmative":[],"negative":[],"question":[],"uses":[],"rules":[{"text":"Sujet : I, you, he, she, it, we, they","example":"She speaks English."},{"text":"Complément : me, you, him, her, it, us, them","example":"I know her."},{"text":"It pour une chose, une idée, le temps ou l'heure","example":"It's cold today."},{"text":"They remplace aussi une personne dont on ne précise pas le genre","example":"Someone left their bag. They'll come back."}],"markers":[],"examples":[{"en":"He loves them.","fr":"Il les adore."},{"en":"Can you help us?","fr":"Peux-tu nous aider ?"}],"mistakes":[{"wrong":"Is raining.","right":"It's raining.","why":"Le sujet est obligatoire, même s'il ne désigne rien."},{"wrong":"I like she.","right":"I like her.","why":"Après le verbe, il faut le pronom complément."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"Une femme, sujet de la phrase : she.","id":"d6ef2a4f-5faf-8ebc-a578-40796c582476","type":"choice","prompt":{"instruction":"Remplace « My mother ».","question":"My mother is a teacher. ___ is a teacher.","options":["She","Her","It"]},"answers":["She"]},{"position":2,"difficulty":1,"explanation":"Après le verbe, on emploie le pronom complément.","id":"1ef09ee5-6231-8f40-a161-3633b162cc69","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"This is Paul. Do you know ___?","options":["his","he","him"]},"answers":["him"]},{"position":3,"difficulty":1,"explanation":"Pour la température, le sujet est it.","id":"a05b0592-5c21-8615-ada9-eb1638e76236","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"___ is hot in here.","options":["He","It","There"]},"answers":["It"]},{"position":4,"difficulty":2,"explanation":"Mes amis, après le verbe : them.","id":"554fdd0e-9e10-8191-a992-cb0d46b90bd0","type":"write","prompt":{"instruction":"Remplace les mots entre parenthèses par un pronom.","question":"I see ___ (my friends) every week.","options":[]},"answers":["them"]},{"position":5,"difficulty":2,"explanation":"Le pronom complément suit le verbe, puis vient to me.","id":"0cebd647-020e-8ee1-a13b-ee759d55b7ac","type":"order","prompt":{"instruction":"Remets les mots dans l'ordre.","question":null,"options":["she","it","gave","to","me"],"end":"."},"answers":["she gave it to me."]},{"position":6,"difficulty":2,"explanation":"Emma et moi, sujet : we.","id":"36f43b21-9e7a-8f66-a358-a3e606b91a3d","type":"write","prompt":{"instruction":"Remplace les mots entre parenthèses par un pronom.","question":"___ (Emma and I) are cousins.","options":[]},"answers":["we"]}]},
{"slug":"to-be","topic":"structure","level":"A1","title_fr":"Le verbe to be","title_en":"The verb to be","position":102,"content":{"section":"beginner","explanation_fr":"Be veut dire « être ». Il sert aussi pour l'âge et pour des sensations comme la faim ou le froid, là où le français dit « avoir ».","explanation_en":"Use be to say who, what, where or how someone is.","affirmative":[{"text":"I am, you / we / they are, he / she / it is","example":"I'm French."}],"negative":[{"text":"am / is / are + not","example":"He isn't here."}],"question":[{"text":"Am / Is / Are + sujet ?","example":"Are you ready?"}],"uses":[],"rules":[{"text":"Âge et sensations : be, pas have","example":"I'm hungry and she's twenty."},{"text":"Il y a : there is au singulier, there are au pluriel","example":"There are two beds."}],"markers":[],"examples":[{"en":"We are very happy.","fr":"Nous sommes très heureux."},{"en":"Is there a bank near here?","fr":"Y a-t-il une banque près d'ici ?"}],"mistakes":[{"wrong":"I have 25 years.","right":"I'm 25.","why":"L'âge se dit avec be."},{"wrong":"Do you are tired?","right":"Are you tired?","why":"Be fait ses questions sans do."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"Avec they, be devient are.","id":"3a6d11bd-6ad6-8436-aac6-b3713e69b53f","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"They ___ from Canada.","options":["are","be","is"]},"answers":["are"]},{"position":2,"difficulty":1,"explanation":"L'âge se dit avec be.","id":"7f8f2ad1-f273-8f7d-ae2b-51995ad02dae","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"My daughter ___ six years old.","options":["is","has","are"]},"answers":["is"]},{"position":3,"difficulty":1,"explanation":"Trois chaises, c'est un pluriel : there are.","id":"b3f58df4-6628-8ccb-a5b3-371d9280fa65","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"There ___ three chairs in the kitchen.","options":["is","have","are"]},"answers":["are"]},{"position":4,"difficulty":2,"explanation":"Avec I, la négation est am not, sans contraction de not.","id":"2640a35c-a15c-895e-ae9a-40f105fd49ec","type":"write","prompt":{"instruction":"Mets be à la forme négative.","question":"I ___ (not / be) cold.","options":[]},"answers":["am not","I'm not","'m not","I am not"]},{"position":5,"difficulty":2,"explanation":"Dans une question, be passe devant le sujet.","id":"f9c22af6-6753-84c0-aa80-c2e9ec23513a","type":"order","prompt":{"instruction":"Remets les mots dans l'ordre.","question":null,"options":["at","your","is","brother","home"],"end":"?"},"answers":["is your brother at home?"]},{"position":6,"difficulty":2,"explanation":"La faim se dit avec be : I'm hungry.","id":"9017d1bd-aff6-8d8f-a7f7-de04f6c0eddd","type":"write","prompt":{"instruction":"Traduis en anglais.","question":"J'ai faim.","options":[]},"answers":["I'm hungry","I am hungry"]}]},
{"slug":"to-have","topic":"structure","level":"A1","title_fr":"Le verbe to have","title_en":"The verb to have","position":103,"content":{"section":"beginner","explanation_fr":"Have veut dire « avoir » au sens de posséder. À l'oral, surtout en anglais britannique, on dit souvent have got. Have sert aussi dans beaucoup d'expressions comme have lunch.","explanation_en":"Use have to say what you own, or for meals and activities.","affirmative":[{"text":"I / you / we / they have, he / she / it has","example":"She has a dog."}],"negative":[{"text":"don't / doesn't have, ou haven't / hasn't got","example":"I don't have time."}],"question":[{"text":"Do / Does + sujet + have ? ou Have / Has + sujet + got ?","example":"Do you have a pen?"}],"uses":[],"rules":[{"text":"Repas et moments : have, sans got","example":"We have lunch at noon."}],"markers":[],"examples":[{"en":"He has two sisters.","fr":"Il a deux sœurs."},{"en":"Have you got a car?","fr":"Est-ce que tu as une voiture ?"},{"en":"Have a nice day!","fr":"Bonne journée !"}],"mistakes":[{"wrong":"She have a car.","right":"She has a car.","why":"Avec he, she et it, have devient has."},{"wrong":"I haven't a car.","right":"I don't have a car.","why":"Aujourd'hui, on dit don't have ou haven't got."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"My flat, c'est it : has.","id":"12a3d9e1-ba53-8ca9-a69a-be7c4f6eb0a9","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"My flat ___ a big balcony.","options":["is","has","have"]},"answers":["has"]},{"position":2,"difficulty":1,"explanation":"Avec you, la question se forme avec do.","id":"da796720-bd7f-8d62-a1b8-1a4fd97f71b5","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"___ you have any brothers or sisters?","options":["Are","Do","Does"]},"answers":["Do"]},{"position":3,"difficulty":1,"explanation":"Pour un repas, on dit have, jamais have got.","id":"5445e18e-4410-8eae-afb3-b7b83aae23ce","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"We usually ___ breakfast at eight.","options":["have got","have","are"]},"answers":["have"]},{"position":4,"difficulty":2,"explanation":"Doesn't have, sans -s, ou hasn't got.","id":"62e7a23e-da99-8dc0-a182-c18a6ca18dac","type":"write","prompt":{"instruction":"Mets have à la forme négative.","question":"He ___ (not / have) a job at the moment.","options":[]},"answers":["doesn't have","hasn't got","does not have","has not got"]},{"position":5,"difficulty":2,"explanation":"Does, le sujet, puis have à sa forme de base.","id":"fabe30e6-e38a-8b1f-a864-c80a7389ac97","type":"order","prompt":{"instruction":"Remets les mots dans l'ordre.","question":null,"options":["have","a","bike","does","she"],"end":"?"},"answers":["does she have a bike?"]},{"position":6,"difficulty":2,"explanation":"We have a dog, ou we've got a dog à l'oral.","id":"a4ed016b-1095-8143-ae68-4e88f6eddbc5","type":"write","prompt":{"instruction":"Traduis en anglais.","question":"Nous avons un chien.","options":[]},"answers":["we have a dog","we have got a dog","we've a dog","we've got a dog"]}]},
{"slug":"articles","topic":"structure","level":"A1","title_fr":"Les articles a, an, the","title_en":"Articles","position":104,"content":{"section":"beginner","explanation_fr":"A et an parlent d'une chose parmi d'autres, the d'une chose précise que l'on connaît déjà. Pour parler en général, l'anglais ne met pas d'article.","explanation_en":"Use a or an for one of many, the for a specific one, and no article for things in general.","affirmative":[],"negative":[],"question":[],"uses":[],"rules":[{"text":"A devant un son de consonne, an devant un son de voyelle","example":"a car, an apple, an hour, a university"},{"text":"The pour une chose précise","example":"The keys are on the table."},{"text":"Pas d'article pour parler en général","example":"I love music. Dogs are friendly."},{"text":"A ou an devant un métier","example":"She's a nurse."}],"markers":[],"examples":[{"en":"I need an umbrella.","fr":"J'ai besoin d'un parapluie."},{"en":"The film was great.","fr":"Le film était super."},{"en":"Children learn quickly.","fr":"Les enfants apprennent vite."}],"mistakes":[{"wrong":"I like the chocolate.","right":"I like chocolate.","why":"Le chocolat en général : pas d'article."},{"wrong":"He is doctor.","right":"He is a doctor.","why":"Un métier au singulier demande a ou an."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"Old commence par un son de voyelle : an.","id":"3d893f1e-c81c-8421-ab58-5e4098e2f9af","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"She has ___ old car.","options":["some","a","an"]},"answers":["an"]},{"position":2,"difficulty":1,"explanation":"Un métier prend un article, et engineer commence par une voyelle.","id":"109e4c50-412b-8002-a58d-d8b2176e3069","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"My father is ___ engineer.","options":["an","(rien)","a"]},"answers":["an"]},{"position":3,"difficulty":2,"explanation":"On sait de quelle porte il s'agit : the.","id":"ec3ce1d3-3508-834c-a4c2-a6ebc83ed51f","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"Can you close ___ door, please?","options":["the","an","a"]},"answers":["the"]},{"position":4,"difficulty":2,"explanation":"La vie en général : pas d'article.","id":"3b392975-f565-800b-a56b-322aceef208f","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"___ life is short.","options":["(rien)","The","A"]},"answers":["(rien)"]},{"position":5,"difficulty":3,"explanation":"Le h de hour est muet : le mot commence par un son de voyelle.","id":"62ca7229-f543-8574-a2ca-146fda7851cc","type":"write","prompt":{"instruction":"Écris a ou an.","question":"I'll be back in ___ hour.","options":[]},"answers":["an"]},{"position":6,"difficulty":3,"explanation":"University commence par le son « you », qui compte comme une consonne.","id":"ec8cd4e4-88d9-8620-a8c2-d5b74a77cd9a","type":"write","prompt":{"instruction":"Écris a ou an.","question":"He studies at ___ university in Perth.","options":[]},"answers":["a"]}]},
{"slug":"plurals","topic":"structure","level":"A1","title_fr":"Le pluriel des noms","title_en":"Plural nouns","position":105,"content":{"section":"beginner","explanation_fr":"La plupart des noms prennent -s au pluriel. Certains ont une forme irrégulière, et d'autres, comme information, ne se comptent pas et restent au singulier.","explanation_en":"Add -s to most nouns. Some nouns are irregular, and some cannot be counted.","affirmative":[],"negative":[],"question":[],"uses":[],"rules":[{"text":"En général : + s","example":"one book, two books"},{"text":"Après -s, -sh, -ch, -x : + es","example":"a bus, two buses"},{"text":"Consonne + y : -ies","example":"a city, two cities"},{"text":"Irréguliers à connaître","example":"man, men ; woman, women ; child, children ; foot, feet ; person, people"},{"text":"Indénombrables : pas de pluriel","example":"some advice, some furniture, some news"}],"markers":[],"examples":[{"en":"These boxes are heavy.","fr":"Ces cartons sont lourds."},{"en":"There were a lot of people.","fr":"Il y avait beaucoup de monde."}],"mistakes":[{"wrong":"two childs","right":"two children","why":"Child a un pluriel irrégulier."},{"wrong":"some informations","right":"some information","why":"Information ne se compte pas en anglais."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"Woman devient women.","id":"320373ce-a4bf-8037-aa61-78c2babf7caa","type":"choice","prompt":{"instruction":"Choisis le bon pluriel.","question":"one woman, two ___","options":["women","womens","womans"]},"answers":["women"]},{"position":2,"difficulty":1,"explanation":"Consonne + y donne -ies.","id":"576cc278-7a59-8f94-ac39-577f6d78f474","type":"write","prompt":{"instruction":"Écris le pluriel.","question":"a baby, two ___","options":[]},"answers":["babies"]},{"position":3,"difficulty":1,"explanation":"Après -ch, on ajoute -es.","id":"f8318059-4602-8160-a17e-a282ee499f14","type":"write","prompt":{"instruction":"Écris le pluriel.","question":"one watch, two ___","options":[]},"answers":["watches"]},{"position":4,"difficulty":2,"explanation":"Advice ne se compte pas.","id":"9556c410-22f1-814d-afe7-610878710d75","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"Can you give me some ___?","options":["advice","advices","an advice"]},"answers":["advice"]},{"position":5,"difficulty":2,"explanation":"People est un pluriel en anglais.","id":"1104c771-cce5-8338-a82f-997b7f827c6d","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"The people in this town ___ very friendly.","options":["are","is","be"]},"answers":["are"]},{"position":6,"difficulty":3,"explanation":"Knife, life ou wife changent -fe en -ves.","id":"cfb05e6f-3112-8d5f-aca3-ed313082b963","type":"write","prompt":{"instruction":"Écris le pluriel.","question":"one knife, two ___","options":[]},"answers":["knives"]}]},
{"slug":"determiners","topic":"structure","level":"A1","title_fr":"Les déterminants","title_en":"Determiners","position":106,"content":{"section":"beginner","explanation_fr":"Les déterminants précisent le nom : lequel (this, that), à qui (my, her) ou combien (some, any, much, many). Contrairement au français, le possessif s'accorde avec le possesseur : his pour un homme, her pour une femme.","explanation_en":"Determiners tell us which one, whose, or how many.","affirmative":[],"negative":[],"question":[],"uses":[],"rules":[{"text":"This et these pour ce qui est proche, that et those pour ce qui est loin","example":"This chair is free. Those shoes are nice."},{"text":"Possessifs : my, your, his, her, its, our, their","example":"Anna loves her brother."},{"text":"Some dans une affirmation, any dans une négation ou une question","example":"I have some bread, but I don't have any butter."},{"text":"Many avec ce qui se compte, much avec le reste","example":"How many eggs? How much milk?"}],"markers":[],"examples":[{"en":"Whose bag is this? It's my bag.","fr":"À qui est ce sac ? C'est mon sac."},{"en":"We don't have much time.","fr":"Nous n'avons pas beaucoup de temps."}],"mistakes":[{"wrong":"Marie loves his husband.","right":"Marie loves her husband.","why":"Le possesseur est Marie : her."},{"wrong":"How much people?","right":"How many people?","why":"Les personnes se comptent : many."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"Le possesseur est Tom : his.","id":"85cd3a7f-c923-8cef-a4ae-c3a3affd2925","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"Tom is visiting ___ mother.","options":["her","his","him"]},"answers":["his"]},{"position":2,"difficulty":1,"explanation":"Pluriel et proche : these.","id":"9a9149c2-24e4-8b4b-a4c5-3c68923a4447","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"I like ___ shoes here.","options":["that","these","this"]},"answers":["these"]},{"position":3,"difficulty":1,"explanation":"Le sucre ne se compte pas : much.","id":"85e34edb-cf51-893c-a7e0-c251b7bd0726","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"How ___ sugar do you want?","options":["many","any","much"]},"answers":["much"]},{"position":4,"difficulty":2,"explanation":"Phrase négative : any.","id":"5b5db1f4-4b8c-8f4e-abff-ce74fed9f08f","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"There isn't ___ milk in the fridge.","options":["many","some","any"]},"answers":["any"]},{"position":5,"difficulty":2,"explanation":"Quand on propose quelque chose, on emploie some, même dans une question.","id":"4a6e4290-ba5e-8126-a71e-c49f275ae9f6","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"Would you like ___ coffee?","options":["some","any","many"]},"answers":["some"]},{"position":6,"difficulty":2,"explanation":"Les possesseurs sont they : their.","id":"23b52f6b-e491-8211-aeb3-fbd43a621c31","type":"write","prompt":{"instruction":"Écris le bon possessif.","question":"The students are waiting for ___ teacher.","options":[]},"answers":["their"]}]},
{"slug":"prepositions","topic":"structure","level":"A1","title_fr":"Les prépositions de base","title_en":"Basic prepositions","position":107,"content":{"section":"beginner","explanation_fr":"In, on et at servent pour le temps et le lieu. In désigne un espace ou une longue période, on une surface ou un jour, at un point ou une heure précise.","explanation_en":"Use in for spaces and long periods, on for surfaces and days, at for points and clock times.","affirmative":[],"negative":[],"question":[],"uses":[],"rules":[{"text":"Temps : at + heure, on + jour, in + mois ou année","example":"at 6, on Monday, in July"},{"text":"Lieu : in un espace, on une surface, at un point","example":"in the room, on the wall, at the bus stop"},{"text":"To pour une destination, sauf avec home","example":"I'm going to school. I'm going home."},{"text":"By pour un moyen de transport, sauf on foot","example":"by train, on foot"}],"markers":[],"examples":[{"en":"The meeting is on Friday at 10.","fr":"La réunion est vendredi à 10 heures."},{"en":"She lives in Paris.","fr":"Elle habite à Paris."}],"mistakes":[{"wrong":"I'm arriving at Monday.","right":"I'm arriving on Monday.","why":"Avec un jour, on emploie on."},{"wrong":"I go at the beach.","right":"I go to the beach.","why":"Une destination demande to."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"Avec un mois : in.","id":"5aae611d-732c-844f-a326-cec5971144d9","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"My birthday is ___ March.","options":["on","at","in"]},"answers":["in"]},{"position":2,"difficulty":1,"explanation":"Avec une heure : at.","id":"465d97a8-8c81-8fb4-aa2b-bbafda11bc03","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"The film starts ___ 8 p.m.","options":["at","in","on"]},"answers":["at"]},{"position":3,"difficulty":1,"explanation":"Le téléphone est posé sur une surface : on.","id":"d0daf66d-bd60-852e-ab48-73eb1080ab7b","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"Your phone is ___ the table.","options":["to","on","at"]},"answers":["on"]},{"position":4,"difficulty":2,"explanation":"Avec un jour : on.","id":"58a5ddab-a380-8a52-a8c8-5a0f0ebcc012","type":"write","prompt":{"instruction":"Écris la préposition.","question":"See you ___ Saturday!","options":[]},"answers":["on"]},{"position":5,"difficulty":2,"explanation":"Avec go, home s'emploie sans préposition.","id":"152d8eb0-e0ce-8b95-a3af-a5643f97f8f7","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"What time do you go ___?","options":["to home","at home","home"]},"answers":["home"]},{"position":6,"difficulty":3,"explanation":"Moyen de transport : by, sans article.","id":"c97f8db6-43a0-8f24-a302-7119ec876c53","type":"write","prompt":{"instruction":"Écris la préposition.","question":"We went to Melbourne ___ car.","options":[]},"answers":["by"]}]},
{"slug":"word-order","topic":"structure","level":"A1","title_fr":"Construire une phrase","title_en":"Word order","position":108,"content":{"section":"beginner","explanation_fr":"L'ordre normal est sujet, verbe, complément, puis lieu et temps. L'adjectif se place avant le nom et ne prend jamais de -s.","explanation_en":"The usual order is subject, verb, object, place, time.","affirmative":[],"negative":[],"question":[],"uses":[],"rules":[{"text":"Sujet + verbe + complément + lieu + temps","example":"I bought this bag in Paris last year."},{"text":"Adjectif avant le nom, toujours invariable","example":"two red cars"},{"text":"Rien entre le verbe et son complément","example":"She speaks English very well."},{"text":"Question : mot interrogatif + auxiliaire + sujet + verbe","example":"Where do they work?"}],"markers":[],"examples":[{"en":"He reads the news at home every morning.","fr":"Il lit les informations chez lui tous les matins."},{"en":"It's a beautiful old house.","fr":"C'est une belle maison ancienne."}],"mistakes":[{"wrong":"I like very much this song.","right":"I like this song very much.","why":"Le complément suit directement le verbe."},{"wrong":"a car blue","right":"a blue car","why":"L'adjectif se place avant le nom."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"Les adjectifs se placent avant le nom, la taille avant la couleur.","id":"15d72d31-e5a9-844b-aef4-c5105e9c1f52","type":"order","prompt":{"instruction":"Remets les mots dans l'ordre.","question":null,"options":["a","small","black","have","I","dog"],"end":"."},"answers":["I have a small black dog."]},{"position":2,"difficulty":1,"explanation":"Le complément suit directement le verbe.","id":"eccfa4ce-d2e8-8a76-ac0b-6e02cb8ef231","type":"choice","prompt":{"instruction":"Choisis la phrase correcte.","question":"« J'aime beaucoup ce livre. »","options":["I like very much this book.","I like this book very much.","I very much this book like."]},"answers":["I like this book very much."]},{"position":3,"difficulty":1,"explanation":"Le lieu vient avant le temps.","id":"ef955d11-edb8-829f-ae48-df7740c15ef7","type":"order","prompt":{"instruction":"Remets les mots dans l'ordre.","question":null,"options":["in","tennis","we","park","on","play","the","Sundays"],"end":"."},"answers":["we play tennis in the park on Sundays.","on Sundays we play tennis in the park","we play tennis on Sundays in the park"]},{"position":4,"difficulty":2,"explanation":"Mot interrogatif, auxiliaire, sujet, verbe.","id":"761e663b-0db1-816b-af87-116d3b5721f8","type":"order","prompt":{"instruction":"Remets les mots dans l'ordre.","question":null,"options":["you","work","go","how","to","do"],"end":"?"},"answers":["how do you go to work?"]},{"position":5,"difficulty":2,"explanation":"L'adjectif est invariable.","id":"6ad56756-6caf-8243-aa56-84537dfda400","type":"choice","prompt":{"instruction":"Choisis la bonne forme.","question":"They have three ___ children.","options":["youngs","young","younges"]},"answers":["young"]},{"position":6,"difficulty":3,"explanation":"L'adverbe de fréquence se place avant le verbe, l'adjectif avant le nom.","id":"72a023c5-ea99-8dd4-a52f-ab15c5a29313","type":"order","prompt":{"instruction":"Remets les mots dans l'ordre.","question":null,"options":["old","watch","at","parents","films","often","my","night"],"end":"."},"answers":["my parents often watch old films at night.","often my parents watch old films at night","at night my parents often watch old films"]}]},
{"slug":"auxiliaries","topic":"structure","level":"A2","title_fr":"Les auxiliaires be, do, have","title_en":"Auxiliary verbs","position":109,"content":{"section":"beginner","explanation_fr":"Les auxiliaires aident à construire les questions, les négations et les temps. Do sert au présent simple et au prétérit, be aux formes en -ing et au passif, have au present perfect. On les reprend aussi pour répondre brièvement.","explanation_en":"Auxiliary verbs help to make questions, negatives and tenses.","affirmative":[],"negative":[],"question":[],"uses":[],"rules":[{"text":"Do, does, did + forme de base","example":"Did you call her?"},{"text":"Be + verbe en -ing","example":"They are waiting."},{"text":"Have, has + participe passé","example":"Has he left?"},{"text":"Réponse courte : on reprend l'auxiliaire","example":"Do you smoke? No, I don't."},{"text":"Question de confirmation : auxiliaire contraire + pronom","example":"You live here, don't you?"}],"markers":[],"examples":[{"en":"Are you coming? Yes, I am.","fr":"Tu viens ? Oui."},{"en":"She doesn't know, does she?","fr":"Elle ne sait pas, n'est-ce pas ?"}],"mistakes":[{"wrong":"Do you like tea? Yes, I like.","right":"Do you like tea? Yes, I do.","why":"La réponse courte reprend l'auxiliaire."},{"wrong":"Did you went?","right":"Did you go?","why":"Did porte déjà le passé."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"Finished est un participe passé : have.","id":"5bf56657-ff87-8e1c-a009-9053c5a1c793","type":"choice","prompt":{"instruction":"Choisis l'auxiliaire.","question":"___ they finished?","options":["Do","Have","Are"]},"answers":["Have"]},{"position":2,"difficulty":1,"explanation":"Avec un verbe en -ing : be.","id":"6c883d09-7715-8335-acaf-9b5967cef926","type":"choice","prompt":{"instruction":"Choisis l'auxiliaire.","question":"___ it raining?","options":["Has","Does","Is"]},"answers":["Is"]},{"position":3,"difficulty":2,"explanation":"On reprend l'auxiliaire de la question.","id":"41b1cfc8-eced-8156-af40-87ee61aeb447","type":"write","prompt":{"instruction":"Complète la réponse courte.","question":"Does your brother drive? Yes, he ___.","options":[]},"answers":["does"]},{"position":4,"difficulty":2,"explanation":"On reprend did à la forme négative.","id":"53c2f7b1-0a5c-8b22-a255-35b32b2e98e2","type":"write","prompt":{"instruction":"Complète la réponse courte.","question":"Did you like the food? No, I ___.","options":[]},"answers":["didn't","did not"]},{"position":5,"difficulty":3,"explanation":"Phrase affirmative avec are : la question reprend aren't.","id":"e24b0ef7-0135-8934-a02d-ca6971442e8c","type":"choice","prompt":{"instruction":"Complète la question.","question":"You're tired, ___ you?","options":["aren't","are","don't"]},"answers":["aren't"]},{"position":6,"difficulty":3,"explanation":"Présent simple affirmatif avec she : doesn't.","id":"e4527e4c-9e48-8e61-a1d2-9cbf442a2156","type":"choice","prompt":{"instruction":"Complète la question.","question":"She speaks Spanish, ___ she?","options":["isn't","doesn't","does"]},"answers":["doesn't"]}]},
{"slug":"comparatives","topic":"structure","level":"A2","title_fr":"Les comparatifs","title_en":"Comparatives","position":201,"content":{"section":"intermediate","explanation_fr":"Pour comparer deux choses, on ajoute -er à un adjectif court et on place more devant un adjectif long. « Que » se dit than.","explanation_en":"Use -er or more to compare two things.","affirmative":[],"negative":[],"question":[],"uses":[],"rules":[{"text":"Adjectif court + er + than","example":"Sydney is bigger than Perth."},{"text":"More + adjectif long + than","example":"This book is more interesting than that one."},{"text":"Irréguliers","example":"good, better ; bad, worse ; far, further"},{"text":"As + adjectif + as : « aussi … que »","example":"She's as tall as me."}],"markers":[],"examples":[{"en":"It's cheaper to take the bus.","fr":"C'est moins cher de prendre le bus."},{"en":"Today is not as cold as yesterday.","fr":"Il fait moins froid qu'hier."}],"mistakes":[{"wrong":"more easy","right":"easier","why":"Easy est court et finit par -y : easier."},{"wrong":"He is taller that me.","right":"He is taller than me.","why":"« Que » se dit than dans une comparaison."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"Le -y devient -i devant -er.","id":"19d85b76-3604-8ca7-a9e9-53afd82c4b47","type":"write","prompt":{"instruction":"Mets l'adjectif au comparatif.","question":"My bag is ___ (heavy) than yours.","options":[]},"answers":["heavier"]},{"position":2,"difficulty":1,"explanation":"Difficult est un adjectif long : more.","id":"1857ec29-49bf-8886-a5f3-a7726cc0cfa5","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"This exercise is ___ than the first one.","options":["more difficult","difficulter","most difficult"]},"answers":["more difficult"]},{"position":3,"difficulty":1,"explanation":"Après un comparatif : than.","id":"e9ca1081-ea5a-8e50-a9b6-3c018d61dc50","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"She's older ___ her husband.","options":["as","than","that"]},"answers":["than"]},{"position":4,"difficulty":2,"explanation":"Good est irrégulier : better.","id":"83c4c621-d14a-8c72-a69f-c4e08325db8e","type":"write","prompt":{"instruction":"Mets l'adjectif au comparatif.","question":"The weather is ___ (good) today.","options":[]},"answers":["better"]},{"position":5,"difficulty":2,"explanation":"Not as + adjectif + as : « pas aussi … que ».","id":"2b865ae9-1232-8532-a6b9-71f2cf8c6429","type":"order","prompt":{"instruction":"Remets les mots dans l'ordre.","question":null,"options":["as","as","flat","big","is","my","not","yours"],"end":"."},"answers":["my flat is not as big as yours.","yours is not as big as my flat"]},{"position":6,"difficulty":3,"explanation":"Hot double son t : hotter.","id":"893b6b27-c5b3-8234-ac26-b9d25bdc08c6","type":"write","prompt":{"instruction":"Mets l'adjectif au comparatif.","question":"It's ___ (hot) here than in France.","options":[]},"answers":["hotter"]}]},
{"slug":"superlatives","topic":"structure","level":"A2","title_fr":"Les superlatifs","title_en":"Superlatives","position":202,"content":{"section":"intermediate","explanation_fr":"Le superlatif désigne l'élément qui dépasse tous les autres d'un groupe. On dit the + -est pour un adjectif court, the most pour un adjectif long.","explanation_en":"Use the + -est or the most to compare one thing with all the others.","affirmative":[],"negative":[],"question":[],"uses":[],"rules":[{"text":"The + adjectif court + est","example":"the oldest house in the street"},{"text":"The most + adjectif long","example":"the most expensive hotel"},{"text":"Irréguliers","example":"good, the best ; bad, the worst ; far, the furthest"},{"text":"In devant un lieu ou un groupe","example":"the highest mountain in the world"}],"markers":[],"examples":[{"en":"It's the best beach in the area.","fr":"C'est la meilleure plage de la région."},{"en":"What's the most useful word?","fr":"Quel est le mot le plus utile ?"}],"mistakes":[{"wrong":"the most big city","right":"the biggest city","why":"Big est court : -est."},{"wrong":"the best restaurant of the city","right":"the best restaurant in the city","why":"Devant un lieu, on emploie in."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"Adjectif court : + est.","id":"4b4c82d5-8e2f-85c5-a568-e8e67e02a3dc","type":"write","prompt":{"instruction":"Mets l'adjectif au superlatif.","question":"This is the ___ (cheap) room we have.","options":[]},"answers":["cheapest"]},{"position":2,"difficulty":1,"explanation":"Beautiful est long : the most.","id":"34507784-1f12-8644-a291-4a3876fa0ea9","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"It was the ___ day of my life.","options":["more beautiful","most beautiful","beautifullest"]},"answers":["most beautiful"]},{"position":3,"difficulty":1,"explanation":"Devant un groupe ou un lieu : in.","id":"d8a6ec8e-c8e9-8d37-aa0b-5c94a3979c6a","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"He's the tallest player ___ the team.","options":["in","of","than"]},"answers":["in"]},{"position":4,"difficulty":2,"explanation":"Bad est irrégulier : the worst.","id":"95e4ead9-c90a-8809-a55d-c8ada1007f3b","type":"write","prompt":{"instruction":"Mets l'adjectif au superlatif.","question":"That was the ___ (bad) film I've ever seen.","options":[]},"answers":["worst"]},{"position":5,"difficulty":2,"explanation":"Mot interrogatif, be, puis le superlatif.","id":"3679e8f5-34bf-8955-ad6f-1f244270b2f0","type":"order","prompt":{"instruction":"Remets les mots dans l'ordre.","question":null,"options":["Australia","what","is","biggest","the","in","city"],"end":"?"},"answers":["what is the biggest city in Australia?"]},{"position":6,"difficulty":3,"explanation":"Le -y devient -i devant -est.","id":"5fb76866-e7c2-8c2b-a0a3-504b2a43b3f8","type":"write","prompt":{"instruction":"Mets l'adjectif au superlatif.","question":"Monday is the ___ (busy) day of the week.","options":[]},"answers":["busiest"]}]},
{"slug":"modals","topic":"modal","level":"A2","title_fr":"Les verbes modaux","title_en":"Modal verbs","position":203,"content":{"section":"intermediate","explanation_fr":"Can, could, must, should, may et might ajoutent une idée au verbe : capacité, permission, obligation, conseil ou probabilité. Ils sont invariables et suivis du verbe sans to.","explanation_en":"Modal verbs add meaning such as ability, advice, obligation or possibility.","affirmative":[],"negative":[],"question":[],"uses":[],"rules":[{"text":"Capacité : can au présent, could au passé","example":"I can swim. I could swim when I was five."},{"text":"Demande polie : could, would","example":"Could you help me?"},{"text":"Obligation : must ou have to","example":"You must wear a helmet. I have to work tomorrow."},{"text":"Interdiction : mustn't. Absence d'obligation : don't have to","example":"You mustn't park here. You don't have to pay."},{"text":"Conseil : should","example":"You should see a doctor."},{"text":"Probabilité : may, might","example":"It might rain."}],"markers":[],"examples":[{"en":"Can I sit here?","fr":"Je peux m'asseoir ici ?"},{"en":"She shouldn't drive so fast.","fr":"Elle ne devrait pas conduire si vite."}],"mistakes":[{"wrong":"He cans swim.","right":"He can swim.","why":"Un modal ne prend jamais de -s."},{"wrong":"You should to go.","right":"You should go.","why":"Après un modal, le verbe n'a pas de to."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"Après un modal, le verbe est à sa forme de base.","id":"5e70cbfb-c019-8c88-a751-f3d05142bc96","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"She can ___ three languages.","options":["speaks","to speak","speak"]},"answers":["speak"]},{"position":2,"difficulty":1,"explanation":"Should sert à conseiller.","id":"cfc08ed3-8944-80de-aa52-f5aeaf9c96f1","type":"choice","prompt":{"instruction":"Donne un conseil.","question":"You look tired. You ___ go to bed early.","options":["can't","should","mustn't"]},"answers":["should"]},{"position":3,"difficulty":2,"explanation":"Ce n'est pas obligatoire : don't have to. Mustn't voudrait dire que c'est interdit.","id":"e13332ec-2bda-8fec-a3a4-8b81b52867c0","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"It's free. You ___ pay.","options":["don't have to","mustn't","shouldn't to"]},"answers":["don't have to"]},{"position":4,"difficulty":2,"explanation":"C'est interdit : mustn't.","id":"02746a12-8c6e-823e-a7fc-77ea20939f8d","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"You ___ use your phone during the exam. It's forbidden.","options":["don't have to","might","mustn't"]},"answers":["mustn't"]},{"position":5,"difficulty":2,"explanation":"Could passe devant le sujet pour une demande polie.","id":"ce83e5bd-980d-81c1-a3f4-035dedfc9103","type":"order","prompt":{"instruction":"Remets les mots dans l'ordre.","question":null,"options":["please","open","window","could","the","you"],"end":"?"},"answers":["could you open the window, please?","please could you open the window"]},{"position":6,"difficulty":3,"explanation":"Ce n'est pas certain : might.","id":"0dbf6a20-752c-8c51-aad7-d4a265d5a52b","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"Take a jacket. It ___ be cold tonight.","options":["might","can't","must to"]},"answers":["might"]},{"position":7,"difficulty":3,"explanation":"Have to se conjugue, contrairement à must : he has to.","id":"1eb8d450-3458-80de-a7e3-c33f5370a35b","type":"write","prompt":{"instruction":"Complète avec have to à la bonne forme.","question":"My brother ___ (have to) get up at five every day.","options":[]},"answers":["has to"]}]},
{"slug":"adverbs","topic":"structure","level":"A2","title_fr":"Les adverbes","title_en":"Adverbs","position":204,"content":{"section":"intermediate","explanation_fr":"Un adverbe dit comment, à quelle fréquence ou à quel degré. Beaucoup se forment avec l'adjectif + -ly. L'adjectif décrit un nom, l'adverbe un verbe.","explanation_en":"Adverbs describe how, how often or how much something happens.","affirmative":[],"negative":[],"question":[],"uses":[],"rules":[{"text":"Adjectif + ly","example":"slow, slowly ; easy, easily"},{"text":"Irréguliers","example":"good, well ; fast, fast ; hard, hard"},{"text":"Fréquence : avant le verbe, mais après be","example":"I often cook. She is always late."},{"text":"Manière : à la fin","example":"He speaks slowly."}],"markers":[],"examples":[{"en":"You speak English very well.","fr":"Tu parles très bien anglais."},{"en":"They usually arrive on time.","fr":"D'habitude, ils arrivent à l'heure."}],"mistakes":[{"wrong":"She sings good.","right":"She sings well.","why":"Good décrit un nom, well un verbe."},{"wrong":"He works hardly.","right":"He works hard.","why":"Hardly veut dire « à peine »."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"Adjectif + ly.","id":"a02f7832-34e2-869c-ab1c-5243677cba87","type":"write","prompt":{"instruction":"Transforme l'adjectif en adverbe.","question":"Please drive ___ (careful).","options":[]},"answers":["carefully"]},{"position":2,"difficulty":1,"explanation":"Well est l'adverbe de good.","id":"6e3c5d22-c72a-81d9-a44c-a58530f6ff67","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"He plays the guitar very ___.","options":["good","goodly","well"]},"answers":["well"]},{"position":3,"difficulty":2,"explanation":"L'adverbe de fréquence se place après be.","id":"e852a8bc-5978-895d-a9e9-f6a24825b98a","type":"choice","prompt":{"instruction":"Choisis la phrase correcte.","question":"« Elle est toujours en retard. »","options":["She is always late.","She always is late.","She is late always."]},"answers":["She is always late."]},{"position":4,"difficulty":2,"explanation":"Le -y devient -i devant -ly.","id":"6307202a-11d2-8b46-a445-1a2d447eb0d7","type":"write","prompt":{"instruction":"Transforme l'adjectif en adverbe.","question":"I found the hotel ___ (easy).","options":[]},"answers":["easily"]},{"position":5,"difficulty":2,"explanation":"L'adverbe de fréquence se place avant le verbe.","id":"3e82c9c9-8145-8f3f-a9c1-27d3b5e01517","type":"order","prompt":{"instruction":"Remets les mots dans l'ordre.","question":null,"options":["home","at","I","work","sometimes"],"end":"."},"answers":["I sometimes work at home.","sometimes I work at home","I work at home sometimes"]},{"position":6,"difficulty":3,"explanation":"Hard garde la même forme. Hardly veut dire « à peine ».","id":"fff469ee-9254-8d59-a2c3-49fedd5f99e3","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"We worked ___ all day, so we're tired.","options":["hard","hardy","hardly"]},"answers":["hard"]}]},
{"slug":"connectors","topic":"style","level":"B1","title_fr":"Les connecteurs","title_en":"Linking words","position":205,"content":{"section":"intermediate","explanation_fr":"Les connecteurs relient les idées : ajout, opposition, cause, conséquence ou but. Certains sont suivis d'une phrase entière, d'autres d'un nom ou d'un verbe en -ing.","explanation_en":"Linking words connect ideas in a sentence or between sentences.","affirmative":[],"negative":[],"question":[],"uses":[],"rules":[{"text":"Cause : because + phrase, because of + nom","example":"We stayed because it was sunny. We left because of the rain."},{"text":"Opposition : although + phrase, despite + nom ou -ing","example":"Although it was late, we went out. Despite the rain, we went out."},{"text":"Contraste entre deux phrases : however","example":"I like it. However, it's expensive."},{"text":"Conséquence : so, therefore","example":"I was ill, so I stayed at home."},{"text":"But : to + verbe","example":"I came here to learn English."}],"markers":[],"examples":[{"en":"He's rich but he isn't happy.","fr":"Il est riche mais il n'est pas heureux."},{"en":"Take a map in case you get lost.","fr":"Prends un plan au cas où tu te perdrais."}],"mistakes":[{"wrong":"Although it was cold, but we swam.","right":"Although it was cold, we swam.","why":"Although suffit : on n'ajoute pas but."},{"wrong":"I came for to see you.","right":"I came to see you.","why":"Le but s'exprime avec to + verbe."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"On donne la cause : because.","id":"50b514b2-2a02-8bf9-a028-95a4adbb1224","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"She didn't come ___ she was ill.","options":["so","although","because"]},"answers":["because"]},{"position":2,"difficulty":1,"explanation":"On donne la conséquence : so.","id":"c8c1f953-beab-806c-a064-f00b8f79f9b0","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"It was raining, ___ we took a taxi.","options":["so","because","although"]},"answers":["so"]},{"position":3,"difficulty":2,"explanation":"Opposition suivie d'une phrase entière : although.","id":"cd40094c-6d50-8e19-a5a4-803a504d1671","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"___ he studied hard, he failed the exam.","options":["Because of","Despite","Although"]},"answers":["Although"]},{"position":4,"difficulty":2,"explanation":"Devant un nom : because of.","id":"02807b2e-a8f7-807a-adbd-39d778235267","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"The flight was cancelled ___ the storm.","options":["because","because of","so"]},"answers":["because of"]},{"position":5,"difficulty":3,"explanation":"Devant un verbe en -ing : despite.","id":"eb2aaa3c-8a23-8cb9-ab81-269865260656","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"___ feeling tired, she finished the race.","options":["Although","Despite","However"]},"answers":["Despite"]},{"position":6,"difficulty":3,"explanation":"However relie deux phrases séparées et se suit d'une virgule.","id":"2064f731-35e3-8169-ab42-8dc70f5bfb05","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"The hotel is small. ___, the rooms are comfortable.","options":["However","Despite","Although"]},"answers":["However"]}]},
{"slug":"indirect-questions","topic":"structure","level":"B1","title_fr":"Les questions indirectes","title_en":"Indirect questions","position":206,"content":{"section":"intermediate","explanation_fr":"Pour être plus poli, on introduit la question par Can you tell me ou Do you know. La suite reprend l'ordre d'une phrase normale : sujet puis verbe, sans do.","explanation_en":"Indirect questions are more polite. Use normal word order after the first part.","affirmative":[],"negative":[],"question":[],"uses":[],"rules":[{"text":"Can you tell me + mot interrogatif + sujet + verbe","example":"Can you tell me where the station is?"},{"text":"Question fermée : if ou whether","example":"Do you know if the shop is open?"},{"text":"Pas de do, does ou did dans la seconde partie","example":"I wonder what time it starts."}],"markers":[],"examples":[{"en":"Could you tell me how much it costs?","fr":"Pourriez-vous me dire combien ça coûte ?"},{"en":"I don't know where she lives.","fr":"Je ne sais pas où elle habite."}],"mistakes":[{"wrong":"Can you tell me where is the bank?","right":"Can you tell me where the bank is?","why":"Le verbe reste après le sujet."},{"wrong":"Do you know what does it mean?","right":"Do you know what it means?","why":"On n'emploie pas does dans la seconde partie."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"Sujet, puis verbe.","id":"1aa366db-255b-8d57-ac03-5e7aca4c197d","type":"choice","prompt":{"instruction":"Choisis la bonne suite.","question":"Can you tell me where ___?","options":["the toilets are","are the toilets","do the toilets are"]},"answers":["the toilets are"]},{"position":2,"difficulty":1,"explanation":"La réponse est oui ou non : if.","id":"6f19b203-5c65-89a0-a4bf-a7b8dea946a0","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"Do you know ___ the museum is open on Mondays?","options":["that","what","if"]},"answers":["if"]},{"position":3,"difficulty":2,"explanation":"Pas de does, et le verbe reprend son -s.","id":"a68f57ff-cfc2-8910-a5bf-1d04789fe47f","type":"choice","prompt":{"instruction":"Choisis la bonne suite.","question":"I don't know what time ___.","options":["does the train leave","the train leaves","leaves the train"]},"answers":["the train leaves"]},{"position":4,"difficulty":2,"explanation":"Après what : le sujet, puis le verbe.","id":"60a13695-3fd5-81c7-a2ae-e9396b961477","type":"order","prompt":{"instruction":"Remets les mots dans l'ordre.","question":null,"options":["me","tell","you","this","what","could","word","means"],"end":"?"},"answers":["could you tell me what this word means?"]},{"position":5,"difficulty":3,"explanation":"Does disparaît, le verbe reprend son -s.","id":"2a0363ad-3b45-8aee-a9b7-8aa31019d0ff","type":"write","prompt":{"instruction":"Rends la question plus polie.","question":"Where does he live? Do you know where ___?","options":[]},"answers":["he lives"]},{"position":6,"difficulty":3,"explanation":"Did disparaît, le verbe passe au prétérit.","id":"38bc3101-c7c1-8b47-a174-f7c9c5864a3a","type":"write","prompt":{"instruction":"Rends la question plus polie.","question":"When did they arrive? Can you tell me when ___?","options":[]},"answers":["they arrived"]}]},
{"slug":"phrasal-verbs","topic":"structure","level":"B1","title_fr":"Les phrasal verbs","title_en":"Phrasal verbs","position":207,"content":{"section":"intermediate","explanation_fr":"Un phrasal verb associe un verbe et une particule comme up, off ou out. L'ensemble a son propre sens, souvent impossible à deviner. Certains peuvent être séparés par leur complément.","explanation_en":"A phrasal verb is a verb with a small word that changes its meaning.","affirmative":[],"negative":[],"question":[],"uses":[],"rules":[{"text":"Séparable : le nom va au milieu ou à la fin","example":"Turn off the light. Turn the light off."},{"text":"Séparable avec un pronom : toujours au milieu","example":"Turn it off."},{"text":"Inséparable : le complément va à la fin","example":"I'm looking for my keys."},{"text":"Après une préposition, le verbe est en -ing","example":"I'm looking forward to seeing you."}],"markers":[],"examples":[{"en":"Can you pick me up at six?","fr":"Peux-tu passer me prendre à six heures ?"},{"en":"We ran out of milk.","fr":"Nous n'avons plus de lait."}],"mistakes":[{"wrong":"Turn off it.","right":"Turn it off.","why":"Le pronom se place entre le verbe et la particule."},{"wrong":"I'm looking my phone.","right":"I'm looking for my phone.","why":"« Chercher » se dit look for."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"Look for veut dire « chercher ».","id":"cadea0fa-2b3c-8a77-af13-ba8281107977","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"I'm looking ___ my glasses. Have you seen them?","options":["at","for","after"]},"answers":["for"]},{"position":2,"difficulty":1,"explanation":"Turn on veut dire « allumer ».","id":"9fb846ce-9147-8dda-ab61-e8471b1a11d5","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"It's dark. Can you turn ___ the light?","options":["out","on","off"]},"answers":["on"]},{"position":3,"difficulty":2,"explanation":"Le pronom se place entre le verbe et la particule.","id":"7e3e954c-98d2-8c0d-a9cf-4666fe4c4017","type":"choice","prompt":{"instruction":"Choisis la phrase correcte.","question":"« Mets-le » (un manteau)","options":["Put it on.","Put it.","Put on it."]},"answers":["Put it on."]},{"position":4,"difficulty":2,"explanation":"Give up veut dire « abandonner ».","id":"41f9da82-91b1-8fb9-ad77-015d1788598e","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"Don't give ___! You're nearly there.","options":["up","off","in it"]},"answers":["up"]},{"position":5,"difficulty":3,"explanation":"To est ici une préposition : le verbe est en -ing.","id":"95f9a770-f064-8eeb-a230-d11527f04b27","type":"write","prompt":{"instruction":"Mets le verbe à la bonne forme.","question":"I'm looking forward to ___ (meet) you.","options":[]},"answers":["meeting"]},{"position":6,"difficulty":3,"explanation":"Look after, « s'occuper de », ne se sépare pas.","id":"7e0fc379-1e50-80df-aae2-766440b36782","type":"order","prompt":{"instruction":"Remets les mots dans l'ordre.","question":null,"options":["her","after","brother","looks","she","little"],"end":"."},"answers":["she looks after her little brother."]}]},
{"slug":"conditionals","topic":"structure","level":"B1","title_fr":"Les conditionnels","title_en":"Conditionals","position":301,"content":{"section":"advanced","explanation_fr":"Une phrase avec if a deux parties. Le temps employé après if dépend de la probabilité : présent pour une condition possible, prétérit pour une situation imaginaire, past perfect pour un passé que l'on ne peut plus changer.","explanation_en":"Conditionals talk about real, imaginary or impossible situations and their results.","affirmative":[],"negative":[],"question":[],"uses":[],"rules":[{"text":"Toujours vrai : if + présent, présent","example":"If you heat ice, it melts."},{"text":"Possible : if + présent, will","example":"If it rains, we'll stay at home."},{"text":"Imaginaire : if + prétérit, would","example":"If I had more time, I would travel."},{"text":"Passé impossible à changer : if + had + participe, would have + participe","example":"If I had known, I would have called."}],"markers":[],"examples":[{"en":"What would you do if you won the lottery?","fr":"Que ferais-tu si tu gagnais au loto ?"},{"en":"If I were you, I'd accept.","fr":"À ta place, j'accepterais."}],"mistakes":[{"wrong":"If I will see him, I'll tell him.","right":"If I see him, I'll tell him.","why":"Après if, on met le présent, pas will."},{"wrong":"If I would have money, I'd buy it.","right":"If I had money, I'd buy it.","why":"Après if, on met le prétérit, pas would."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"Condition possible : présent après if.","id":"01a48859-3b2c-8114-a190-24c3cfba0bb9","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"If you ___ now, you'll catch the bus.","options":["leave","will leave","left"]},"answers":["leave"]},{"position":2,"difficulty":1,"explanation":"Situation imaginaire : would dans l'autre partie.","id":"ead2ed69-7d15-8490-af3b-4089b8523f7e","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"If I had a car, I ___ to work.","options":["would drive","will drive","drove"]},"answers":["would drive"]},{"position":3,"difficulty":2,"explanation":"Situation imaginaire : prétérit après if.","id":"789c5022-8028-8080-aecd-620d916179d4","type":"write","prompt":{"instruction":"Mets le verbe à la bonne forme.","question":"If I ___ (know) the answer, I would tell you.","options":[]},"answers":["knew"]},{"position":4,"difficulty":2,"explanation":"If I were you est la forme habituelle pour conseiller.","id":"88bbc2fa-44e6-8d43-ab2a-13fe5050704a","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"If I ___ you, I'd talk to her.","options":["were","am","would be"]},"answers":["were"]},{"position":5,"difficulty":3,"explanation":"Passé impossible à changer : would have + participe passé.","id":"3108c780-ac05-8935-ae61-b0c8257992bb","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"If we had left earlier, we ___ the train.","options":["won't miss","wouldn't have missed","wouldn't miss"]},"answers":["wouldn't have missed"]},{"position":6,"difficulty":3,"explanation":"Condition passée non réalisée : had + participe passé.","id":"f126b007-2e2b-830f-a44f-cc2ce63b44a2","type":"write","prompt":{"instruction":"Mets le verbe à la bonne forme.","question":"If she ___ (study) more, she would have passed.","options":[]},"answers":["had studied","she'd studied","'d studied"]}]},
{"slug":"passive","topic":"structure","level":"B1","title_fr":"La voix passive","title_en":"The passive","position":302,"content":{"section":"advanced","explanation_fr":"Le passif met en avant ce qui subit l'action, quand on ignore ou que l'on ne précise pas qui l'a faite. Il se forme avec be au temps voulu et le participe passé.","explanation_en":"Use the passive when the action matters more than the person who does it.","affirmative":[],"negative":[],"question":[],"uses":[],"rules":[{"text":"Présent : am / is / are + participe passé","example":"English is spoken here."},{"text":"Prétérit : was / were + participe passé","example":"The bridge was built in 1932."},{"text":"Futur et modaux : will be, can be + participe passé","example":"The work will be finished soon."},{"text":"By introduit celui qui agit","example":"The book was written by a doctor."}],"markers":[],"examples":[{"en":"My bike was stolen last night.","fr":"On m'a volé mon vélo hier soir."},{"en":"Lunch is served at noon.","fr":"Le déjeuner est servi à midi."}],"mistakes":[{"wrong":"The house built in 1900.","right":"The house was built in 1900.","why":"Il faut be avant le participe passé."},{"wrong":"This song was wrote by her.","right":"This song was written by her.","why":"Il faut le participe passé, pas le prétérit."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"Présent passif : is + participe passé.","id":"ac957bfd-8d8f-86ff-a1bc-b29e1b6fcc21","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"Coffee ___ in Brazil.","options":["grows by","is growing","is grown"]},"answers":["is grown"]},{"position":2,"difficulty":1,"explanation":"Pluriel, au passé : were + participe passé.","id":"afa4e532-7896-8b3b-a4dd-a51df7e39576","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"The letters ___ yesterday.","options":["were sent","sent","was sent"]},"answers":["were sent"]},{"position":3,"difficulty":2,"explanation":"Was, puis le participe passé taken.","id":"0a8f84cc-f9cb-855a-aff2-5e573e0e3cb8","type":"write","prompt":{"instruction":"Mets le verbe au passif, au prétérit.","question":"This photo ___ (take) in 1950.","options":[]},"answers":["was taken"]},{"position":4,"difficulty":2,"explanation":"Sujet, be, participe passé, puis by.","id":"b40c7b76-d9f2-8d18-a4dc-7fd421dd167f","type":"order","prompt":{"instruction":"Remets les mots dans l'ordre.","question":null,"options":["car","was","my","the","repaired","by","uncle"],"end":"."},"answers":["the car was repaired by my uncle."]},{"position":5,"difficulty":3,"explanation":"Après will : be + participe passé.","id":"ed2186ce-3051-887b-a327-6ea548456722","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"The results will ___ tomorrow.","options":["announce","been announced","be announced"]},"answers":["be announced"]},{"position":6,"difficulty":3,"explanation":"Les chambres deviennent le sujet : are + participe passé.","id":"55154327-82ac-8152-ade6-15dad7b3c0d6","type":"write","prompt":{"instruction":"Mets la phrase au passif.","question":"Someone cleans the rooms every day. The rooms ___ every day.","options":[]},"answers":["are cleaned"]}]},
{"slug":"reported-speech","topic":"structure","level":"B2","title_fr":"Le discours indirect","title_en":"Reported speech","position":303,"content":{"section":"advanced","explanation_fr":"Pour rapporter des paroles au passé, on recule en général le temps d'un cran : le présent devient prétérit, will devient would. Les pronoms et les repères de temps changent aussi. Tell est suivi de la personne, say ne l'est pas.","explanation_en":"To report what someone said, move the verb one step back in the past.","affirmative":[],"negative":[],"question":[],"uses":[],"rules":[{"text":"Présent, prétérit","example":"« I'm tired. » He said he was tired."},{"text":"Prétérit ou present perfect, past perfect","example":"« I lost it. » She said she had lost it."},{"text":"Will, would ; can, could","example":"« I'll help. » He said he would help."},{"text":"Tell + personne, say sans personne","example":"She told me. She said that."},{"text":"Question : ordre normal, avec if si la réponse est oui ou non","example":"He asked if I was ready."},{"text":"Ordre : tell ou ask + personne + to + verbe","example":"She told me to wait."}],"markers":[],"examples":[{"en":"He said he didn't know.","fr":"Il a dit qu'il ne savait pas."},{"en":"They asked me where I lived.","fr":"Ils m'ont demandé où j'habitais."}],"mistakes":[{"wrong":"She said me that it was late.","right":"She told me that it was late.","why":"Avec une personne : tell."},{"wrong":"He asked me where did I live.","right":"He asked me where I lived.","why":"Dans une question rapportée, l'ordre est celui d'une phrase normale."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"Avec une personne juste après : tell.","id":"9c215021-750b-8bdf-a411-e7f389a16bbc","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"Tom ___ me that he was busy.","options":["told","asked","said"]},"answers":["told"]},{"position":2,"difficulty":1,"explanation":"Le présent simple devient prétérit.","id":"ecf9e3de-23d0-8974-a387-8629d0498da1","type":"choice","prompt":{"instruction":"Rapporte ces paroles : « I like it. »","question":"She said she ___ it.","options":["liked","would like","likes to"]},"answers":["liked"]},{"position":3,"difficulty":2,"explanation":"Will devient would.","id":"6ecbd58f-3563-88f3-a11c-cc8d7d389fe6","type":"write","prompt":{"instruction":"Rapporte ces paroles : « I will call you. »","question":"He said he ___ call me.","options":[]},"answers":["would","he'd","'d"]},{"position":4,"difficulty":2,"explanation":"Am ou are devient was avec I.","id":"46b1183a-dbf1-85f7-ac07-d2bd54344751","type":"write","prompt":{"instruction":"Rapporte cette question : « Are you hungry? »","question":"She asked me if I ___ hungry.","options":[]},"answers":["was"]},{"position":5,"difficulty":3,"explanation":"Pas d'auxiliaire, et le présent devient prétérit.","id":"728d493b-3dda-805a-ad6a-cbea93f68b8b","type":"choice","prompt":{"instruction":"Rapporte cette question : « Where do you work? »","question":"He asked me where I ___.","options":["did work","do work","worked"]},"answers":["worked"]},{"position":6,"difficulty":3,"explanation":"Ordre négatif : not to + verbe.","id":"6ec81870-4224-8bb8-a860-3a06606cae41","type":"choice","prompt":{"instruction":"Rapporte cet ordre : « Don't touch it! »","question":"She told me ___ it.","options":["don't touch","to not touching","not to touch"]},"answers":["not to touch"]},{"position":7,"difficulty":3,"explanation":"Le present perfect devient past perfect.","id":"55b856f4-0910-8790-a0ca-14214c3d27c4","type":"write","prompt":{"instruction":"Rapporte ces paroles : « I have finished. »","question":"He said he ___ (finish).","options":[]},"answers":["had finished","he'd finished","'d finished"]}]},
{"slug":"complex-sentences","topic":"structure","level":"B2","title_fr":"Les structures complexes","title_en":"Complex sentences","position":304,"content":{"section":"advanced","explanation_fr":"Pour relier deux idées dans une même phrase, l'anglais utilise des relatifs (who, which, that, whose), des mots d'opposition (although, despite) et des formes en -ing. Pour insister, on peut aussi placer un adverbe négatif en tête et inverser le sujet et l'auxiliaire.","explanation_en":"Use relative clauses, linking words and participles to join two ideas in one sentence.","affirmative":[],"negative":[],"question":[],"uses":[],"rules":[{"text":"Who pour une personne, which pour une chose, that pour les deux","example":"The woman who called is my aunt."},{"text":"Whose indique la possession","example":"I met a man whose son is a pilot."},{"text":"Which, entre virgules ou après une virgule, ajoute une information","example":"Our house, which is very old, needs a new roof."},{"text":"Although + phrase ; despite + nom ou -ing","example":"Although it was late, we went out. Despite the rain, we went out."},{"text":"Not only, never ou rarely en tête : auxiliaire avant le sujet","example":"Never have I seen such a crowd."},{"text":"Having + participe : une action terminée avant une autre","example":"Having finished his work, he went home."}],"markers":[],"examples":[{"en":"The book that I'm reading is about Australia.","fr":"Le livre que je lis parle de l'Australie."},{"en":"Despite being tired, she kept working.","fr":"Bien qu'elle soit fatiguée, elle a continué à travailler."}],"mistakes":[{"wrong":"The man which lives here is a doctor.","right":"The man who lives here is a doctor.","why":"Pour une personne : who ou that."},{"wrong":"Despite it was cold, we swam.","right":"Although it was cold, we swam.","why":"Devant une phrase complète : although, pas despite."},{"wrong":"My car, that is red, is outside.","right":"My car, which is red, is outside.","why":"Dans une information ajoutée entre virgules : which, pas that."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"Pour une personne qui fait l'action : who.","id":"90cd7a57-14bd-87fa-ab99-4ed355da633c","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"The teacher ___ helped me was very kind.","options":["which","whose","who"]},"answers":["who"]},{"position":2,"difficulty":1,"explanation":"Une phrase complète suit : although.","id":"12fd8b26-128a-8fd4-a3e6-2bfef50acb27","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"___ it was raining, they played outside.","options":["Although","Because of","Despite"]},"answers":["Although"]},{"position":3,"difficulty":2,"explanation":"La mère de cette amie : whose marque la possession.","id":"f42236f4-9da1-8b01-a247-6098f11c5c49","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"She has a friend ___ mother is a judge.","options":["whose","who","which"]},"answers":["whose"]},{"position":4,"difficulty":2,"explanation":"Après despite, le verbe prend -ing.","id":"eab3f5fb-88db-8b6d-a85d-566bd458d5e2","type":"write","prompt":{"instruction":"Mets le verbe à la bonne forme.","question":"Despite ___ (be) ill, he went to work.","options":[]},"answers":["being"]},{"position":5,"difficulty":2,"explanation":"Le nom, la relative « that we saw », puis le verbe principal.","id":"b332120e-cb67-8f63-a899-2efff4bc3032","type":"order","prompt":{"instruction":"Remets les mots dans l'ordre.","question":null,"options":["was","that","saw","the","too","long","we","film"],"end":"."},"answers":["the film that we saw was too long."]},{"position":6,"difficulty":3,"explanation":"Rarely en tête de phrase : l'auxiliaire passe avant le sujet.","id":"a8fb8193-f121-8880-ad9d-de6386963e8a","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"Rarely ___ such a good speech.","options":["I have heard","I heard","have I heard"]},"answers":["have I heard"]},{"position":7,"difficulty":3,"explanation":"Une action terminée avant l'autre : having + participe passé.","id":"d6ad574d-33da-8b58-ae86-9bfd60c45a3b","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"___ the letter, she put it back in the drawer.","options":["Having reading","Having read","Have read"]},"answers":["Having read"]},{"position":8,"difficulty":3,"explanation":"Après une virgule, which reprend toute l'idée qui précède.","id":"080f49a8-c67c-810e-a63d-82fcfd86da72","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"He missed his flight, ___ meant he had to buy a new ticket.","options":["what","which","that"]},"answers":["which"]}]},
{"slug":"idioms","topic":"style","level":"B2","title_fr":"Les expressions idiomatiques","title_en":"Idioms","position":305,"content":{"section":"advanced","explanation_fr":"Une expression idiomatique a un sens que l'on ne devine pas en traduisant chaque mot. On l'apprend en entier, avec une situation. Le verbe se conjugue normalement, mais les autres mots changent rarement.","explanation_en":"An idiom has a meaning that is different from the meaning of its words. Learn it as a whole.","affirmative":[],"negative":[],"question":[],"uses":[{"text":"Très facile","example":"The test was a piece of cake."},{"text":"Très cher","example":"The repairs cost an arm and a leg."},{"text":"Un peu malade","example":"He's under the weather today."},{"text":"Très rarement","example":"We eat out once in a blue moon."},{"text":"Dire la bonne chose","example":"You hit the nail on the head."},{"text":"Révéler un secret","example":"Don't let the cat out of the bag."}],"rules":[{"text":"Le verbe se conjugue","example":"It cost an arm and a leg."},{"text":"Les autres mots restent fixes","example":"It's a piece of cake."},{"text":"Le possessif s'accorde avec la personne","example":"She changed her mind. They changed their minds."},{"text":"La plupart sont familières : à éviter dans un texte formel","example":"I'm feeling a bit under the weather."}],"markers":[],"examples":[{"en":"Let's call it a day.","fr":"Arrêtons-nous là pour aujourd'hui."},{"en":"I'm broke until Friday.","fr":"Je suis fauché jusqu'à vendredi."}],"mistakes":[{"wrong":"It rains ropes.","right":"It's pouring.","why":"Une expression française ne se traduit pas mot à mot."},{"wrong":"It costs the eyes of the head.","right":"It costs an arm and a leg.","why":"L'image change d'une langue à l'autre."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"A piece of cake se dit d'une chose très facile.","id":"642ce03c-1e49-8e51-acb0-7e03e7c2d00f","type":"choice","prompt":{"instruction":"Que veut dire cette phrase ?","question":"The exam was a piece of cake. = It was very ___.","options":["easy","long","sweet"]},"answers":["easy"]},{"position":2,"difficulty":1,"explanation":"Under the weather : pas très en forme, un peu malade.","id":"73c30106-e992-83ed-ab42-5b1d21c36355","type":"choice","prompt":{"instruction":"Que veut dire cette phrase ?","question":"She's under the weather. = She's a little ___.","options":["ill","angry","wet"]},"answers":["ill"]},{"position":3,"difficulty":2,"explanation":"Cost an arm and a leg : coûter très cher.","id":"2972cb6d-ea95-844b-a445-c43cd82c67fc","type":"choice","prompt":{"instruction":"Complète l'expression.","question":"That watch cost an arm and a ___.","options":["head","hand","leg"]},"answers":["leg"]},{"position":4,"difficulty":2,"explanation":"Le verbe se conjugue. Le prétérit de let est let.","id":"7ff7a09f-f8ba-891e-ad39-f639e6277af4","type":"write","prompt":{"instruction":"Mets le verbe à la bonne forme.","question":"It was a surprise party, but Leo ___ (let) the cat out of the bag yesterday.","options":[]},"answers":["let"]},{"position":5,"difficulty":2,"explanation":"Once in a blue moon : très rarement.","id":"e0aad6c9-1d15-8179-ad29-443506c99b72","type":"choice","prompt":{"instruction":"Complète l'expression.","question":"I see him once in a blue ___, maybe every two years.","options":["sea","moon","sky"]},"answers":["moon"]},{"position":6,"difficulty":3,"explanation":"Call it a day : s'arrêter de travailler pour aujourd'hui.","id":"c94027ca-e4fc-8c55-a452-a0433932a965","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"We've done enough for today. Let's ___.","options":["name the day","say it a day","call it a day"]},"answers":["call it a day"]},{"position":7,"difficulty":3,"explanation":"Hit the nail on the head : dire exactement ce qu'il fallait dire.","id":"8dfdf793-c94e-8008-ad57-8fd8140660ce","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"You're exactly right. You've hit the ___ on the head.","options":["point","nail","hammer"]},"answers":["nail"]}]},
{"slug":"nuances","topic":"structure","level":"C1","title_fr":"Les nuances grammaticales","title_en":"Shades of meaning","position":306,"content":{"section":"advanced","explanation_fr":"Deux formes correctes peuvent dire des choses différentes. Le choix entre -ing et to, entre some et any, ou entre deux modaux change le sens de la phrase.","explanation_en":"Two correct forms can have different meanings. Choose the one that says what you mean.","affirmative":[],"negative":[],"question":[],"uses":[],"rules":[{"text":"Stop + -ing : cesser ; stop + to : s'arrêter pour","example":"He stopped smoking. He stopped to smoke."},{"text":"Remember + -ing : un souvenir ; remember + to : ne pas oublier","example":"I remember locking the door. Remember to lock the door."},{"text":"Try + -ing : tester une solution ; try + to : faire un effort","example":"Try restarting it. I tried to lift it."},{"text":"Used to : habitude passée ; be used to + -ing : être habitué","example":"I used to work at night. I'm used to working at night."},{"text":"Few, little : presque pas ; a few, a little : quelques, un peu","example":"Few people came. A few people came."},{"text":"Must have : quasi-certitude ; might have : possibilité ; can't have : quasi-impossibilité","example":"She must have left. She might have left. She can't have left."},{"text":"Needn't have + participe : fait, mais inutile","example":"You needn't have cooked. We've already eaten."}],"markers":[],"examples":[{"en":"I'll never forget meeting her.","fr":"Je n'oublierai jamais notre rencontre."},{"en":"Don't forget to call your mother.","fr":"N'oublie pas d'appeler ta mère."}],"mistakes":[{"wrong":"I'm used to get up early.","right":"I'm used to getting up early.","why":"Dans be used to, to est une préposition : le verbe prend -ing."},{"wrong":"He must to have forgotten.","right":"He must have forgotten.","why":"Après must, pas de to."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"Ne pas oublier de faire : remember to.","id":"28935fbc-261c-888d-adc1-5c20c7763d3f","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"Please remember ___ the windows before you leave.","options":["to close","closing","close"]},"answers":["to close"]},{"position":2,"difficulty":1,"explanation":"Une situation passée qui a changé : used to + verbe.","id":"69a7a63b-09b1-85ff-a5c3-c8500c0ef93a","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"I ___ live in Paris, but I moved in 2020.","options":["use to","used to","am used to"]},"answers":["used to"]},{"position":3,"difficulty":2,"explanation":"Be used to + -ing : être habitué à.","id":"68925564-b757-8097-a1a2-00cba9d7d117","type":"write","prompt":{"instruction":"Mets le verbe à la bonne forme.","question":"She's a nurse, so she's used to ___ (work) at night.","options":[]},"answers":["working"]},{"position":4,"difficulty":2,"explanation":"S'arrêter pour faire autre chose : stop to.","id":"43f79be1-6f19-8618-a0f8-db48784d6023","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"We were thirsty, so we stopped ___ some water.","options":["buy","buying","to buy"]},"answers":["to buy"]},{"position":5,"difficulty":2,"explanation":"Presque aucun étudiant : few, sans a.","id":"05025e59-1843-8569-adfc-d102768d4fa6","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"The lecture was so difficult that ___ students understood it.","options":["few","a little","a few"]},"answers":["few"]},{"position":6,"difficulty":3,"explanation":"Tout l'indique, on est presque sûr : must have + participe passé.","id":"527ca5b8-9003-8573-a03c-2f04adaecebb","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"The lights are off and nobody answers. They ___ gone out.","options":["must have","should have","can't have"]},"answers":["must have"]},{"position":7,"difficulty":3,"explanation":"C'est fait, mais ce n'était pas nécessaire : needn't have.","id":"dbd97655-c855-8f3b-a1a0-b47a5755c7df","type":"choice","prompt":{"instruction":"Complète la phrase.","question":"You ___ have bought milk. We already had plenty.","options":["mustn't","can't","needn't"]},"answers":["needn't"]},{"position":8,"difficulty":3,"explanation":"Un souvenir : remember + -ing.","id":"3e9eae77-4c5d-8462-aadc-933519b24e5e","type":"write","prompt":{"instruction":"Mets le verbe à la bonne forme.","question":"I clearly remember ___ (meet) him for the first time in 2015.","options":[]},"answers":["meeting","having met"]}]},
{"slug":"registers","topic":"style","level":"C1","title_fr":"Les registres formel et informel","title_en":"Formal and informal English","position":307,"content":{"section":"advanced","explanation_fr":"On ne parle pas à un ami comme on écrit à une administration. L'anglais formel évite les contractions, le vocabulaire familier et les ordres directs. L'anglais courant préfère les phrases courtes, les contractions et les phrasal verbs.","explanation_en":"Choose your words for the person you are talking to. Be polite and complete in formal English, short and relaxed with friends.","affirmative":[],"negative":[],"question":[],"uses":[{"text":"S'excuser, en formel","example":"We apologise for the delay."},{"text":"S'excuser, en courant","example":"Sorry I'm late!"},{"text":"Demander des informations, en formel","example":"I am writing to enquire about the course."},{"text":"Demander des informations, en courant","example":"Hi, I've got a question about the course."}],"rules":[{"text":"Formel : formes complètes ; courant : contractions","example":"I am unable to attend. I can't come."},{"text":"Verbe simple en formel, phrasal verb en courant","example":"We received your request. We got your message."},{"text":"Demande formelle : I would be grateful if you could","example":"I would be grateful if you could reply by Friday."},{"text":"Demande courante : can you, could you","example":"Can you let me know by Friday?"},{"text":"Lettre : Dear Sir or Madam, Yours faithfully ; avec un nom : Dear Ms Lee, Yours sincerely","example":"Dear Ms Lee, Thank you for your letter."}],"markers":[],"examples":[{"en":"I look forward to hearing from you.","fr":"Dans l'attente de votre réponse."},{"en":"Talk to you soon!","fr":"À bientôt !"}],"mistakes":[{"wrong":"I look forward to hear from you.","right":"I look forward to hearing from you.","why":"To est ici une préposition : le verbe prend -ing."},{"wrong":"Dear Ms Lee, gimme an answer.","right":"Dear Ms Lee, could you please reply?","why":"Gimme est très familier, à garder pour ses proches."}]},"exercises":[{"position":1,"difficulty":1,"explanation":"Dear, puis le titre et le nom, convient à un message formel.","id":"d536d282-f485-8901-a3e7-3140b5106ddc","type":"choice","prompt":{"instruction":"Choisis la formule adaptée à un e-mail professionnel.","question":"___, thank you for your message.","options":["Hi mate","Dear Mr Brown","Hey Brown"]},"answers":["Dear Mr Brown"]},{"position":2,"difficulty":1,"explanation":"Wanna et grab a coffee sont familiers et naturels entre amis.","id":"bec152d0-27e2-8e6b-ab06-23bf83ca07e0","type":"choice","prompt":{"instruction":"Choisis la phrase adaptée à un ami.","question":"___ later?","options":["Wanna grab a coffee","Would you be available for a meeting","Might I request your presence"]},"answers":["Wanna grab a coffee"]},{"position":3,"difficulty":2,"explanation":"Apologise est le verbe habituel pour s'excuser dans un texte formel.","id":"ea3bcbf2-b4a5-8aa2-a4ad-78ee694c001a","type":"choice","prompt":{"instruction":"Complète cette lettre formelle.","question":"We ___ for the inconvenience.","options":["apologise","are so sorry guys","feel bad"]},"answers":["apologise"]},{"position":4,"difficulty":2,"explanation":"Après look forward to, le verbe prend -ing.","id":"5dacde0e-5e63-8e42-a226-36e8685a6d69","type":"write","prompt":{"instruction":"Mets le verbe à la bonne forme.","question":"I look forward to ___ (meet) you.","options":[]},"answers":["meeting"]},{"position":5,"difficulty":2,"explanation":"I would be grateful if you could : une demande polie et formelle.","id":"e551887f-4490-8711-a543-a11a5e8c0d82","type":"choice","prompt":{"instruction":"Complète cette demande formelle.","question":"I would be ___ if you could send me the form.","options":["grateful","thanks","cool"]},"answers":["grateful"]},{"position":6,"difficulty":3,"explanation":"Provide est plus formel que give.","id":"ce120151-124b-8386-a488-2d2bb80281ac","type":"choice","prompt":{"instruction":"Choisis le verbe le plus formel.","question":"Could you please ___ your order number?","options":["provide","hand over","give us"]},"answers":["provide"]},{"position":7,"difficulty":3,"explanation":"Avec un nom : Yours sincerely. Avec Dear Sir or Madam : Yours faithfully.","id":"3ba2fae8-c6b9-8c0f-a6d6-200d8bccea8b","type":"choice","prompt":{"instruction":"Termine une lettre qui commence par « Dear Ms Lee ».","question":"Yours ___,","options":["faithfully","love","sincerely"]},"answers":["sincerely"]}]},
{"slug":"irregular-verbs","topic":"tense","level":"A2","position":99,"title_fr":"Les verbes irréguliers","title_en":"Irregular verbs","content":{"section":"tenses","explanation_fr":"Le prétérit et le participe passé de ces 80 verbes ne suivent pas la règle en -ed. Les premiers de la liste sont les plus utiles : apprends-les par petits groupes, à voix haute.","explanation_en":"These verbs do not take -ed in the past. Learn the most useful ones first.","affirmative":[],"negative":[],"question":[],"uses":[],"rules":[],"markers":[],"examples":[{"en":"I went home early.","fr":"Je suis rentré tôt."},{"en":"She has written a book.","fr":"Elle a écrit un livre."}],"mistakes":[]},"exercises":[{"id":"749d626b-1633-8e22-ab72-7fe09eb05482","type":"write","position":1,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to be (être)","options":[]},"answers":["was","were"],"explanation":"be, was ou were, been."},{"id":"3fa12afe-d5ef-852c-ad59-da05a20621fe","type":"write","position":2,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to be (être)","options":[]},"answers":["been"],"explanation":"be, was ou were, been."},{"id":"86b864f8-412e-8c71-a2b5-edc4962ea42e","type":"write","position":3,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to have (avoir)","options":[]},"answers":["had"],"explanation":"have, had, had."},{"id":"c6ebab4f-2ab2-8f0b-aa7e-4211054706fe","type":"write","position":4,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to have (avoir)","options":[]},"answers":["had"],"explanation":"have, had, had."},{"id":"8b4ee7f3-6145-8fde-a028-d5cf0b315c63","type":"write","position":5,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to do (faire)","options":[]},"answers":["did"],"explanation":"do, did, done."},{"id":"3189dd9a-cac9-85d9-a931-15315770ae71","type":"write","position":6,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to do (faire)","options":[]},"answers":["done"],"explanation":"do, did, done."},{"id":"785d71ad-e82b-8462-a8a5-5b86026d2e00","type":"write","position":7,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to go (aller)","options":[]},"answers":["went"],"explanation":"go, went, gone."},{"id":"ab472efb-e571-8056-a06c-4f44030097f1","type":"write","position":8,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to go (aller)","options":[]},"answers":["gone"],"explanation":"go, went, gone."},{"id":"ea527138-b095-810c-a8e9-07363b9b841c","type":"write","position":9,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to say (dire)","options":[]},"answers":["said"],"explanation":"say, said, said."},{"id":"577b5a6f-f6d6-8a1e-a45c-7349692752db","type":"write","position":10,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to say (dire)","options":[]},"answers":["said"],"explanation":"say, said, said."},{"id":"000aa2e3-db02-8d08-a878-1b6e1f8b1a18","type":"write","position":11,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to get (obtenir)","options":[]},"answers":["got"],"explanation":"get, got, got ou gotten."},{"id":"30a41d8a-0c37-88e5-af81-61c1cda468ed","type":"write","position":12,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to get (obtenir)","options":[]},"answers":["got","gotten"],"explanation":"get, got, got ou gotten."},{"id":"470e85ae-6f31-8d1e-af96-9db80574dd05","type":"write","position":13,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to make (fabriquer)","options":[]},"answers":["made"],"explanation":"make, made, made."},{"id":"9afc5ade-781f-8ad0-ace9-1fb0c612059d","type":"write","position":14,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to make (fabriquer)","options":[]},"answers":["made"],"explanation":"make, made, made."},{"id":"06342472-d879-8930-a8da-6ba657c59423","type":"write","position":15,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to know (savoir)","options":[]},"answers":["knew"],"explanation":"know, knew, known."},{"id":"dc93869d-6a8f-8939-aa73-d376d622c662","type":"write","position":16,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to know (savoir)","options":[]},"answers":["known"],"explanation":"know, knew, known."},{"id":"0424ecd4-1535-8c72-ad47-ad82e17c7438","type":"write","position":17,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to think (penser)","options":[]},"answers":["thought"],"explanation":"think, thought, thought."},{"id":"342a89c3-9cda-8713-ab20-2dfe7cd706cb","type":"write","position":18,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to think (penser)","options":[]},"answers":["thought"],"explanation":"think, thought, thought."},{"id":"90f68b1a-d0a0-85ec-a177-2c93783ffe92","type":"write","position":19,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to take (prendre)","options":[]},"answers":["took"],"explanation":"take, took, taken."},{"id":"fa0c216d-238f-8b22-a865-a2011b925ca6","type":"write","position":20,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to take (prendre)","options":[]},"answers":["taken"],"explanation":"take, took, taken."},{"id":"34712a03-795a-8381-a800-1085d7f6cf7b","type":"write","position":21,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to see (voir)","options":[]},"answers":["saw"],"explanation":"see, saw, seen."},{"id":"54a5561d-ba97-848e-aff5-bc27ff6460c3","type":"write","position":22,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to see (voir)","options":[]},"answers":["seen"],"explanation":"see, saw, seen."},{"id":"96e8164f-0e64-8fe3-aa23-b8d12d61eeba","type":"write","position":23,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to come (venir)","options":[]},"answers":["came"],"explanation":"come, came, come."},{"id":"85bb4e75-cd2c-8695-a449-20cd06a4ea68","type":"write","position":24,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to come (venir)","options":[]},"answers":["come"],"explanation":"come, came, come."},{"id":"1eb1b05a-aae4-873e-aa56-d456e03fe3e6","type":"write","position":25,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to give (donner)","options":[]},"answers":["gave"],"explanation":"give, gave, given."},{"id":"7d7c24bc-aaa5-8feb-adcc-d4a631757185","type":"write","position":26,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to give (donner)","options":[]},"answers":["given"],"explanation":"give, gave, given."},{"id":"20a2e70c-026b-89cf-a6c2-1c767820bed0","type":"write","position":27,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to find (trouver)","options":[]},"answers":["found"],"explanation":"find, found, found."},{"id":"6621b1d7-0bf7-8505-ad95-cb35b8690e4b","type":"write","position":28,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to find (trouver)","options":[]},"answers":["found"],"explanation":"find, found, found."},{"id":"898530a3-55d9-8106-a98b-d06c565f5852","type":"write","position":29,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to tell (raconter)","options":[]},"answers":["told"],"explanation":"tell, told, told."},{"id":"d3fb336c-5a1d-8b56-abaf-dc6c78ae2b8d","type":"write","position":30,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to tell (raconter)","options":[]},"answers":["told"],"explanation":"tell, told, told."},{"id":"93329c8b-2cc4-8de1-a128-8ff350300f49","type":"write","position":31,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to feel (ressentir)","options":[]},"answers":["felt"],"explanation":"feel, felt, felt."},{"id":"1a0499d2-73b2-8f41-aef0-a19839af38ef","type":"write","position":32,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to feel (ressentir)","options":[]},"answers":["felt"],"explanation":"feel, felt, felt."},{"id":"f75b7e62-18b6-805e-a66c-f4c55db23fc9","type":"write","position":33,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to become (devenir)","options":[]},"answers":["became"],"explanation":"become, became, become."},{"id":"65e37aa3-d2fb-8681-ab9d-3481749559d4","type":"write","position":34,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to become (devenir)","options":[]},"answers":["become"],"explanation":"become, became, become."},{"id":"e9f7d82a-161c-8e78-a1d5-767e69e2fe02","type":"write","position":35,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to leave (partir)","options":[]},"answers":["left"],"explanation":"leave, left, left."},{"id":"1154fd95-9175-8709-a9e6-84090c449fed","type":"write","position":36,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to leave (partir)","options":[]},"answers":["left"],"explanation":"leave, left, left."},{"id":"cbc586a2-c4ec-8896-a82a-066a3b2e418b","type":"write","position":37,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to put (mettre)","options":[]},"answers":["put"],"explanation":"put, put, put."},{"id":"78624f94-09b2-8035-a696-0ec766f9738e","type":"write","position":38,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to put (mettre)","options":[]},"answers":["put"],"explanation":"put, put, put."},{"id":"c4339ff9-06f5-88fd-a350-a46cc7d2258d","type":"write","position":39,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to mean (signifier)","options":[]},"answers":["meant"],"explanation":"mean, meant, meant."},{"id":"bedd3d59-ccd2-8293-a785-d521440af5a7","type":"write","position":40,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to mean (signifier)","options":[]},"answers":["meant"],"explanation":"mean, meant, meant."},{"id":"2b17d326-9f8c-8a09-a501-236cc650def6","type":"write","position":41,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to keep (garder)","options":[]},"answers":["kept"],"explanation":"keep, kept, kept."},{"id":"28cd7d43-a1df-8129-a588-c673445a13e1","type":"write","position":42,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to keep (garder)","options":[]},"answers":["kept"],"explanation":"keep, kept, kept."},{"id":"3405b993-3886-8e20-a09c-6f51816eb2de","type":"write","position":43,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to let (laisser)","options":[]},"answers":["let"],"explanation":"let, let, let."},{"id":"affecfb8-8158-8f27-aec0-bf2b44d659b6","type":"write","position":44,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to let (laisser)","options":[]},"answers":["let"],"explanation":"let, let, let."},{"id":"e968c94e-8b0d-84cf-ab6f-31769ecb6e87","type":"write","position":45,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to begin (commencer)","options":[]},"answers":["began"],"explanation":"begin, began, begun."},{"id":"84c42bee-854a-8956-a7ea-0fb0864c5b52","type":"write","position":46,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to begin (commencer)","options":[]},"answers":["begun"],"explanation":"begin, began, begun."},{"id":"d327209b-6f2c-80e5-acce-aa491a795c99","type":"write","position":47,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to show (montrer)","options":[]},"answers":["showed"],"explanation":"show, showed, shown ou showed."},{"id":"2df73b1a-72ef-8137-a674-1e8fbd8d70ee","type":"write","position":48,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to show (montrer)","options":[]},"answers":["shown","showed"],"explanation":"show, showed, shown ou showed."},{"id":"c413f84c-c640-888a-ac21-0866e852bd22","type":"write","position":49,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to hear (entendre)","options":[]},"answers":["heard"],"explanation":"hear, heard, heard."},{"id":"38b257e7-543d-8467-a6c7-8a068d3c8b25","type":"write","position":50,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to hear (entendre)","options":[]},"answers":["heard"],"explanation":"hear, heard, heard."},{"id":"63b5be70-ff25-89f8-a44e-80c2f5a7692f","type":"write","position":51,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to run (courir)","options":[]},"answers":["ran"],"explanation":"run, ran, run."},{"id":"154c561d-1808-8a4b-a190-d66026eb77c4","type":"write","position":52,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to run (courir)","options":[]},"answers":["run"],"explanation":"run, ran, run."},{"id":"6ca3591c-0847-8209-a6eb-057b9d654c9e","type":"write","position":53,"difficulty":1,"prompt":{"instruction":"Écris le prétérit.","question":"to hold (tenir)","options":[]},"answers":["held"],"explanation":"hold, held, held."},{"id":"243b1f34-69b2-895d-a6b8-1b780950af70","type":"write","position":54,"difficulty":1,"prompt":{"instruction":"Écris le participe passé.","question":"to hold (tenir)","options":[]},"answers":["held"],"explanation":"hold, held, held."},{"id":"b9282a35-945a-8fb6-a009-0e37cf009780","type":"write","position":55,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to bring (apporter)","options":[]},"answers":["brought"],"explanation":"bring, brought, brought."},{"id":"9cdd92ba-6cb4-8e89-aea4-1540f81e4801","type":"write","position":56,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to bring (apporter)","options":[]},"answers":["brought"],"explanation":"bring, brought, brought."},{"id":"a323c490-be21-8d0a-a975-9b66cb04bd11","type":"write","position":57,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to write (écrire)","options":[]},"answers":["wrote"],"explanation":"write, wrote, written."},{"id":"d559afe7-6642-8f5b-abcf-da94ab11c849","type":"write","position":58,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to write (écrire)","options":[]},"answers":["written"],"explanation":"write, wrote, written."},{"id":"9ed482f2-20f4-8652-a45d-49ca1819a044","type":"write","position":59,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to sit (être assis)","options":[]},"answers":["sat"],"explanation":"sit, sat, sat."},{"id":"750ef25b-fe03-8481-a26e-8d7d3900909a","type":"write","position":60,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to sit (être assis)","options":[]},"answers":["sat"],"explanation":"sit, sat, sat."},{"id":"6f7b5011-d4e9-8bae-a4ed-899c07e6c302","type":"write","position":61,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to stand (être debout)","options":[]},"answers":["stood"],"explanation":"stand, stood, stood."},{"id":"8def9cae-aeb8-8882-abdd-67217f1990b9","type":"write","position":62,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to stand (être debout)","options":[]},"answers":["stood"],"explanation":"stand, stood, stood."},{"id":"af00bca5-6d3e-8e54-a450-9cb635412fe3","type":"write","position":63,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to lose (perdre)","options":[]},"answers":["lost"],"explanation":"lose, lost, lost."},{"id":"f2a2caa3-fd9a-8edc-ad08-7feb7ddb159a","type":"write","position":64,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to lose (perdre)","options":[]},"answers":["lost"],"explanation":"lose, lost, lost."},{"id":"06b01630-6e14-855c-a0aa-d1bcb733bbbf","type":"write","position":65,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to pay (payer)","options":[]},"answers":["paid"],"explanation":"pay, paid, paid."},{"id":"c6cbb0ea-f5dc-8f30-ae24-25456067b3fe","type":"write","position":66,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to pay (payer)","options":[]},"answers":["paid"],"explanation":"pay, paid, paid."},{"id":"aa20dffa-3b94-875d-a84f-3725c637eca3","type":"write","position":67,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to meet (rencontrer)","options":[]},"answers":["met"],"explanation":"meet, met, met."},{"id":"516471c7-56f6-89d4-abdf-804954082d29","type":"write","position":68,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to meet (rencontrer)","options":[]},"answers":["met"],"explanation":"meet, met, met."},{"id":"5f2dd8c3-c87d-82e1-a8da-9752ba5b5e86","type":"write","position":69,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to set (régler)","options":[]},"answers":["set"],"explanation":"set, set, set."},{"id":"0dd1a792-8a55-8931-a523-a38c6d68215e","type":"write","position":70,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to set (régler)","options":[]},"answers":["set"],"explanation":"set, set, set."},{"id":"859bbd97-e39b-8ecc-afaa-7f8b9658807d","type":"write","position":71,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to lead (mener)","options":[]},"answers":["led"],"explanation":"lead, led, led."},{"id":"dd4854cc-881c-8f29-ac78-3be35cb5d4fe","type":"write","position":72,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to lead (mener)","options":[]},"answers":["led"],"explanation":"lead, led, led."},{"id":"9e4be0f8-df98-8d8d-a955-34d93ed2861a","type":"write","position":73,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to understand (comprendre)","options":[]},"answers":["understood"],"explanation":"understand, understood, understood."},{"id":"a92b3067-dd7b-8f99-ac4b-ef41f327ecaa","type":"write","position":74,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to understand (comprendre)","options":[]},"answers":["understood"],"explanation":"understand, understood, understood."},{"id":"e1c0ed3a-4cb8-8903-adf9-1a5bee0c9006","type":"write","position":75,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to speak (parler)","options":[]},"answers":["spoke"],"explanation":"speak, spoke, spoken."},{"id":"af389377-e5a8-89d3-a83d-619b7c64e0d6","type":"write","position":76,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to speak (parler)","options":[]},"answers":["spoken"],"explanation":"speak, spoke, spoken."},{"id":"501b655c-649b-8e49-af8d-b41e8f9a1a78","type":"write","position":77,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to read (lire)","options":[]},"answers":["read"],"explanation":"read, read, read."},{"id":"5f7dbbe3-75ee-8e04-a3d3-1b7bf975e0e8","type":"write","position":78,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to read (lire)","options":[]},"answers":["read"],"explanation":"read, read, read."},{"id":"e22d0fd4-9475-8f1f-ac95-3e806308ef3f","type":"write","position":79,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to spend (dépenser)","options":[]},"answers":["spent"],"explanation":"spend, spent, spent."},{"id":"9291860a-6811-89e0-aaeb-d84dd0a20120","type":"write","position":80,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to spend (dépenser)","options":[]},"answers":["spent"],"explanation":"spend, spent, spent."},{"id":"acc5141a-1cf5-84f8-a082-cd81b0daac91","type":"write","position":81,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to grow (grandir)","options":[]},"answers":["grew"],"explanation":"grow, grew, grown."},{"id":"d45cbc99-3d3b-8b97-a6dd-813ca9a2ba9b","type":"write","position":82,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to grow (grandir)","options":[]},"answers":["grown"],"explanation":"grow, grew, grown."},{"id":"35660e6c-b308-84cc-aee2-793ce784be67","type":"write","position":83,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to win (gagner)","options":[]},"answers":["won"],"explanation":"win, won, won."},{"id":"ed0b373b-1c17-898b-acf4-d3de3db76f63","type":"write","position":84,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to win (gagner)","options":[]},"answers":["won"],"explanation":"win, won, won."},{"id":"c6ecd02f-6706-8159-ae5f-24fcb366da8c","type":"write","position":85,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to teach (enseigner)","options":[]},"answers":["taught"],"explanation":"teach, taught, taught."},{"id":"80dcd019-fab3-8ea5-a24a-36ea7525e72d","type":"write","position":86,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to teach (enseigner)","options":[]},"answers":["taught"],"explanation":"teach, taught, taught."},{"id":"21884372-824d-81cd-acfa-3f71358bd67a","type":"write","position":87,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to buy (acheter)","options":[]},"answers":["bought"],"explanation":"buy, bought, bought."},{"id":"fe7fdee8-82d4-8463-abbf-369fe383cb72","type":"write","position":88,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to buy (acheter)","options":[]},"answers":["bought"],"explanation":"buy, bought, bought."},{"id":"37386ed0-0586-801f-a70c-c82cb010fe52","type":"write","position":89,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to send (envoyer)","options":[]},"answers":["sent"],"explanation":"send, sent, sent."},{"id":"bbe5225c-3f5e-8ad1-a951-857d9dbdfa0c","type":"write","position":90,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to send (envoyer)","options":[]},"answers":["sent"],"explanation":"send, sent, sent."},{"id":"4543a8a7-085d-8df1-a1bc-96b5e0063e6e","type":"write","position":91,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to build (construire)","options":[]},"answers":["built"],"explanation":"build, built, built."},{"id":"b3082c26-e8d0-854e-a113-6e59f0a0913e","type":"write","position":92,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to build (construire)","options":[]},"answers":["built"],"explanation":"build, built, built."},{"id":"607f19b8-fbb7-89a2-ab81-f88913c337b9","type":"write","position":93,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to fall (tomber)","options":[]},"answers":["fell"],"explanation":"fall, fell, fallen."},{"id":"cc7f4870-3914-8e6f-a1fb-95dee22c2e1c","type":"write","position":94,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to fall (tomber)","options":[]},"answers":["fallen"],"explanation":"fall, fell, fallen."},{"id":"1d0ca59e-cf92-83f7-ae6a-2ab2cc069933","type":"write","position":95,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to cut (couper)","options":[]},"answers":["cut"],"explanation":"cut, cut, cut."},{"id":"0e122dd4-18f1-8b74-afb6-f7e1e54b85c4","type":"write","position":96,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to cut (couper)","options":[]},"answers":["cut"],"explanation":"cut, cut, cut."},{"id":"7dd516c5-f6ad-8613-ad36-56fc6baf052f","type":"write","position":97,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to sell (vendre)","options":[]},"answers":["sold"],"explanation":"sell, sold, sold."},{"id":"5116f75c-7fd4-843f-aa50-69b35a085a68","type":"write","position":98,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to sell (vendre)","options":[]},"answers":["sold"],"explanation":"sell, sold, sold."},{"id":"12725c0f-35e2-8409-ae4f-61c984deed7b","type":"write","position":99,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to break (casser)","options":[]},"answers":["broke"],"explanation":"break, broke, broken."},{"id":"5e44e77e-c82e-82b6-a01c-3cda5f1eff25","type":"write","position":100,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to break (casser)","options":[]},"answers":["broken"],"explanation":"break, broke, broken."},{"id":"b4149c9e-5636-8618-a6d4-3fa87836e03b","type":"write","position":101,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to eat (manger)","options":[]},"answers":["ate"],"explanation":"eat, ate, eaten."},{"id":"cb9e8257-b3df-89a0-a66b-6c6d8bead407","type":"write","position":102,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to eat (manger)","options":[]},"answers":["eaten"],"explanation":"eat, ate, eaten."},{"id":"d8fbab78-1f5d-8e71-a71a-e65abe77f8f6","type":"write","position":103,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to drink (boire)","options":[]},"answers":["drank"],"explanation":"drink, drank, drunk."},{"id":"0125fdbf-a812-89fa-a9fd-a3e6c532dd5a","type":"write","position":104,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to drink (boire)","options":[]},"answers":["drunk"],"explanation":"drink, drank, drunk."},{"id":"ab818fd7-c385-8392-a5c8-dcdaabfa5d82","type":"write","position":105,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to sleep (dormir)","options":[]},"answers":["slept"],"explanation":"sleep, slept, slept."},{"id":"11900c9c-ea4f-8d35-a1bc-741d6b0173bd","type":"write","position":106,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to sleep (dormir)","options":[]},"answers":["slept"],"explanation":"sleep, slept, slept."},{"id":"98cca5af-b922-8a51-a961-8a293900605f","type":"write","position":107,"difficulty":2,"prompt":{"instruction":"Écris le prétérit.","question":"to drive (conduire)","options":[]},"answers":["drove"],"explanation":"drive, drove, driven."},{"id":"6af3ea8f-35e2-895e-a79c-ea669b6881ea","type":"write","position":108,"difficulty":2,"prompt":{"instruction":"Écris le participe passé.","question":"to drive (conduire)","options":[]},"answers":["driven"],"explanation":"drive, drove, driven."},{"id":"494719ce-68a7-83cd-a26e-90acb94040c0","type":"write","position":109,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to wear (porter, un vêtement)","options":[]},"answers":["wore"],"explanation":"wear, wore, worn."},{"id":"ef947d7b-97cf-81aa-acc8-24187486faa4","type":"write","position":110,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to wear (porter, un vêtement)","options":[]},"answers":["worn"],"explanation":"wear, wore, worn."},{"id":"453fe33f-3c09-88d9-a6c7-f4673d4d116f","type":"write","position":111,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to choose (choisir)","options":[]},"answers":["chose"],"explanation":"choose, chose, chosen."},{"id":"7dacfb42-99c9-8c74-a941-5652335cb85b","type":"write","position":112,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to choose (choisir)","options":[]},"answers":["chosen"],"explanation":"choose, chose, chosen."},{"id":"bae76b49-fed3-8244-add4-bc957655a2d3","type":"write","position":113,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to catch (attraper)","options":[]},"answers":["caught"],"explanation":"catch, caught, caught."},{"id":"904c1ac0-ff09-8c0a-a183-7253c0731a83","type":"write","position":114,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to catch (attraper)","options":[]},"answers":["caught"],"explanation":"catch, caught, caught."},{"id":"39af53ec-549d-87c6-a3f4-f10f4dfd8561","type":"write","position":115,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to draw (dessiner)","options":[]},"answers":["drew"],"explanation":"draw, drew, drawn."},{"id":"abde06c6-a27d-81ac-add8-ea3c14d148d5","type":"write","position":116,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to draw (dessiner)","options":[]},"answers":["drawn"],"explanation":"draw, drew, drawn."},{"id":"7e23fc12-9aa8-81b4-a392-032cda532727","type":"write","position":117,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to fly (voler, dans les airs)","options":[]},"answers":["flew"],"explanation":"fly, flew, flown."},{"id":"b9323a1c-d044-89d4-a94b-509ca3943e4a","type":"write","position":118,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to fly (voler, dans les airs)","options":[]},"answers":["flown"],"explanation":"fly, flew, flown."},{"id":"0451691d-c885-80aa-aa9d-843c14f058bc","type":"write","position":119,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to forget (oublier)","options":[]},"answers":["forgot"],"explanation":"forget, forgot, forgotten."},{"id":"1e326e0d-161f-8053-afa3-e4cecbf9efea","type":"write","position":120,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to forget (oublier)","options":[]},"answers":["forgotten"],"explanation":"forget, forgot, forgotten."},{"id":"ad3921a0-cd80-8dbc-ad0a-21967471a451","type":"write","position":121,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to sing (chanter)","options":[]},"answers":["sang"],"explanation":"sing, sang, sung."},{"id":"08b0980b-e073-8529-a7fa-6e096432f408","type":"write","position":122,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to sing (chanter)","options":[]},"answers":["sung"],"explanation":"sing, sang, sung."},{"id":"3e1384d1-da2a-89f5-a90f-ccc87018414d","type":"write","position":123,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to swim (nager)","options":[]},"answers":["swam"],"explanation":"swim, swam, swum."},{"id":"ed3c27c0-0c4c-8567-afd9-c4bd9ead38eb","type":"write","position":124,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to swim (nager)","options":[]},"answers":["swum"],"explanation":"swim, swam, swum."},{"id":"f451d463-103f-885d-af8b-b82c722f16a2","type":"write","position":125,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to throw (lancer)","options":[]},"answers":["threw"],"explanation":"throw, threw, thrown."},{"id":"d7546b7e-3f6f-8d13-ab98-e9137c8e46c0","type":"write","position":126,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to throw (lancer)","options":[]},"answers":["thrown"],"explanation":"throw, threw, thrown."},{"id":"fb83c1d3-6c83-82d4-ad36-3df3b8b159cd","type":"write","position":127,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to wake (se réveiller)","options":[]},"answers":["woke"],"explanation":"wake, woke, woken."},{"id":"313e0b25-cc09-8e95-a6d5-ef5f799aeabb","type":"write","position":128,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to wake (se réveiller)","options":[]},"answers":["woken"],"explanation":"wake, woke, woken."},{"id":"2154cf96-0d0a-8d65-a9c8-84fe2e2af871","type":"write","position":129,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to cost (coûter)","options":[]},"answers":["cost"],"explanation":"cost, cost, cost."},{"id":"9815975f-4e93-830f-a9cc-fb21d31b9926","type":"write","position":130,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to cost (coûter)","options":[]},"answers":["cost"],"explanation":"cost, cost, cost."},{"id":"3456360d-ade9-8568-a798-1f3c91c53c44","type":"write","position":131,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to hurt (blesser)","options":[]},"answers":["hurt"],"explanation":"hurt, hurt, hurt."},{"id":"0d2f4bae-9a36-83fc-a282-5af820010082","type":"write","position":132,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to hurt (blesser)","options":[]},"answers":["hurt"],"explanation":"hurt, hurt, hurt."},{"id":"46355ac2-332c-880f-a09c-08cdf152384a","type":"write","position":133,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to hit (frapper)","options":[]},"answers":["hit"],"explanation":"hit, hit, hit."},{"id":"b7c8c65d-8c68-8b9e-acc5-c6c8c97dede4","type":"write","position":134,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to hit (frapper)","options":[]},"answers":["hit"],"explanation":"hit, hit, hit."},{"id":"1fb414fd-2167-8a85-a4b0-9781574f1990","type":"write","position":135,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to shut (fermer)","options":[]},"answers":["shut"],"explanation":"shut, shut, shut."},{"id":"53e8052f-448d-8c19-acf2-2a7c5a81b13b","type":"write","position":136,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to shut (fermer)","options":[]},"answers":["shut"],"explanation":"shut, shut, shut."},{"id":"8e7e9b59-aef5-80e0-acab-d950dfb4af61","type":"write","position":137,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to lend (prêter)","options":[]},"answers":["lent"],"explanation":"lend, lent, lent."},{"id":"2b4e6aee-6470-8943-a06a-8992138564d9","type":"write","position":138,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to lend (prêter)","options":[]},"answers":["lent"],"explanation":"lend, lent, lent."},{"id":"5f525c4a-3ed1-8d90-ab60-3cd4b3051c20","type":"write","position":139,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to steal (voler, dérober)","options":[]},"answers":["stole"],"explanation":"steal, stole, stolen."},{"id":"3dd4c57f-f001-86c7-a000-7f0395214464","type":"write","position":140,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to steal (voler, dérober)","options":[]},"answers":["stolen"],"explanation":"steal, stole, stolen."},{"id":"5381c93e-887b-8397-a6d8-7c7522790549","type":"write","position":141,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to hide (cacher)","options":[]},"answers":["hid"],"explanation":"hide, hid, hidden."},{"id":"33435c07-ade1-8572-acc8-5b9ebce653f2","type":"write","position":142,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to hide (cacher)","options":[]},"answers":["hidden"],"explanation":"hide, hid, hidden."},{"id":"35f4ce08-91e7-8ac4-aa94-bfc0962cb04f","type":"write","position":143,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to ride (monter, à vélo, à cheval)","options":[]},"answers":["rode"],"explanation":"ride, rode, ridden."},{"id":"9b2d24eb-a274-83eb-a156-0e19ef972eba","type":"write","position":144,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to ride (monter, à vélo, à cheval)","options":[]},"answers":["ridden"],"explanation":"ride, rode, ridden."},{"id":"f9013033-5e9b-88da-a426-abfe7baad64c","type":"write","position":145,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to rise (s'élever)","options":[]},"answers":["rose"],"explanation":"rise, rose, risen."},{"id":"fd4723bd-4463-82ec-afac-9029bf0847b5","type":"write","position":146,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to rise (s'élever)","options":[]},"answers":["risen"],"explanation":"rise, rose, risen."},{"id":"a2204d4c-5bab-8a85-acfb-05776e5bb680","type":"write","position":147,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to ring (sonner)","options":[]},"answers":["rang"],"explanation":"ring, rang, rung."},{"id":"a09e59f9-1b8c-8c99-a5eb-b61c043bb9c7","type":"write","position":148,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to ring (sonner)","options":[]},"answers":["rung"],"explanation":"ring, rang, rung."},{"id":"582e0dc6-a7b9-8252-a409-ecad89b2afdc","type":"write","position":149,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to fight (se battre)","options":[]},"answers":["fought"],"explanation":"fight, fought, fought."},{"id":"0213cd53-3502-8ab8-a851-bd0018b93d7b","type":"write","position":150,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to fight (se battre)","options":[]},"answers":["fought"],"explanation":"fight, fought, fought."},{"id":"d6a80fcb-76ce-8c19-afbd-31163d237541","type":"write","position":151,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to feed (nourrir)","options":[]},"answers":["fed"],"explanation":"feed, fed, fed."},{"id":"e37312e5-c98a-8d5c-aafe-bf4bfff1a6af","type":"write","position":152,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to feed (nourrir)","options":[]},"answers":["fed"],"explanation":"feed, fed, fed."},{"id":"252209d2-4703-88ae-aa51-54b78a4b1522","type":"write","position":153,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to shake (secouer)","options":[]},"answers":["shook"],"explanation":"shake, shook, shaken."},{"id":"6cb97202-1367-82b7-a893-21e31156281c","type":"write","position":154,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to shake (secouer)","options":[]},"answers":["shaken"],"explanation":"shake, shook, shaken."},{"id":"4a0f19c6-c6ef-8872-a4a6-f2974aa181ec","type":"write","position":155,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to bite (mordre)","options":[]},"answers":["bit"],"explanation":"bite, bit, bitten."},{"id":"8be793c7-038f-8ca6-abba-d959faa2cc8e","type":"write","position":156,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to bite (mordre)","options":[]},"answers":["bitten"],"explanation":"bite, bit, bitten."},{"id":"625bad01-f2aa-805d-ada8-f8bec1d91ecc","type":"write","position":157,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to blow (souffler)","options":[]},"answers":["blew"],"explanation":"blow, blew, blown."},{"id":"ebdc24c5-25ba-8cef-a1ac-296d91b0735b","type":"write","position":158,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to blow (souffler)","options":[]},"answers":["blown"],"explanation":"blow, blew, blown."},{"id":"ae768af1-4f15-8e6d-acf7-ddc94887028d","type":"write","position":159,"difficulty":3,"prompt":{"instruction":"Écris le prétérit.","question":"to freeze (geler)","options":[]},"answers":["froze"],"explanation":"freeze, froze, frozen."},{"id":"02da35ca-ad97-8eda-a6e7-c6644a305f67","type":"write","position":160,"difficulty":3,"prompt":{"instruction":"Écris le participe passé.","question":"to freeze (geler)","options":[]},"answers":["frozen"],"explanation":"freeze, froze, frozen."}]}
]$contenu$::jsonb,
  $contenu$[
{"base":"be","fr":"être","past":["was","were"],"participle":["been"],"level":"A1","position":1},
{"base":"have","fr":"avoir","past":["had"],"participle":["had"],"level":"A1","position":2},
{"base":"do","fr":"faire","past":["did"],"participle":["done"],"level":"A1","position":3},
{"base":"go","fr":"aller","past":["went"],"participle":["gone"],"level":"A1","position":4},
{"base":"say","fr":"dire","past":["said"],"participle":["said"],"level":"A1","position":5},
{"base":"get","fr":"obtenir","past":["got"],"participle":["got","gotten"],"level":"A1","position":6},
{"base":"make","fr":"fabriquer","past":["made"],"participle":["made"],"level":"A1","position":7},
{"base":"know","fr":"savoir","past":["knew"],"participle":["known"],"level":"A1","position":8},
{"base":"think","fr":"penser","past":["thought"],"participle":["thought"],"level":"A1","position":9},
{"base":"take","fr":"prendre","past":["took"],"participle":["taken"],"level":"A1","position":10},
{"base":"see","fr":"voir","past":["saw"],"participle":["seen"],"level":"A1","position":11},
{"base":"come","fr":"venir","past":["came"],"participle":["come"],"level":"A1","position":12},
{"base":"give","fr":"donner","past":["gave"],"participle":["given"],"level":"A1","position":13},
{"base":"find","fr":"trouver","past":["found"],"participle":["found"],"level":"A1","position":14},
{"base":"tell","fr":"raconter","past":["told"],"participle":["told"],"level":"A1","position":15},
{"base":"feel","fr":"ressentir","past":["felt"],"participle":["felt"],"level":"A1","position":16},
{"base":"become","fr":"devenir","past":["became"],"participle":["become"],"level":"A1","position":17},
{"base":"leave","fr":"partir","past":["left"],"participle":["left"],"level":"A1","position":18},
{"base":"put","fr":"mettre","past":["put"],"participle":["put"],"level":"A1","position":19},
{"base":"mean","fr":"signifier","past":["meant"],"participle":["meant"],"level":"A1","position":20},
{"base":"keep","fr":"garder","past":["kept"],"participle":["kept"],"level":"A1","position":21},
{"base":"let","fr":"laisser","past":["let"],"participle":["let"],"level":"A1","position":22},
{"base":"begin","fr":"commencer","past":["began"],"participle":["begun"],"level":"A1","position":23},
{"base":"show","fr":"montrer","past":["showed"],"participle":["shown","showed"],"level":"A1","position":24},
{"base":"hear","fr":"entendre","past":["heard"],"participle":["heard"],"level":"A1","position":25},
{"base":"run","fr":"courir","past":["ran"],"participle":["run"],"level":"A1","position":26},
{"base":"hold","fr":"tenir","past":["held"],"participle":["held"],"level":"A2","position":27},
{"base":"bring","fr":"apporter","past":["brought"],"participle":["brought"],"level":"A1","position":28},
{"base":"write","fr":"écrire","past":["wrote"],"participle":["written"],"level":"A1","position":29},
{"base":"sit","fr":"être assis","past":["sat"],"participle":["sat"],"level":"A1","position":30},
{"base":"stand","fr":"être debout","past":["stood"],"participle":["stood"],"level":"A2","position":31},
{"base":"lose","fr":"perdre","past":["lost"],"participle":["lost"],"level":"A2","position":32},
{"base":"pay","fr":"payer","past":["paid"],"participle":["paid"],"level":"A1","position":33},
{"base":"meet","fr":"rencontrer","past":["met"],"participle":["met"],"level":"A1","position":34},
{"base":"set","fr":"régler","past":["set"],"participle":["set"],"level":"A1","position":35},
{"base":"lead","fr":"mener","past":["led"],"participle":["led"],"level":"B1","position":36},
{"base":"understand","fr":"comprendre","past":["understood"],"participle":["understood"],"level":"A2","position":37},
{"base":"speak","fr":"parler","past":["spoke"],"participle":["spoken"],"level":"A1","position":38},
{"base":"read","fr":"lire","past":["read"],"participle":["read"],"level":"A1","position":39},
{"base":"spend","fr":"dépenser","past":["spent"],"participle":["spent"],"level":"A1","position":40},
{"base":"grow","fr":"grandir","past":["grew"],"participle":["grown"],"level":"A1","position":41},
{"base":"win","fr":"gagner","past":["won"],"participle":["won"],"level":"A1","position":42},
{"base":"teach","fr":"enseigner","past":["taught"],"participle":["taught"],"level":"A1","position":43},
{"base":"buy","fr":"acheter","past":["bought"],"participle":["bought"],"level":"A1","position":44},
{"base":"send","fr":"envoyer","past":["sent"],"participle":["sent"],"level":"A2","position":45},
{"base":"build","fr":"construire","past":["built"],"participle":["built"],"level":"A1","position":46},
{"base":"fall","fr":"tomber","past":["fell"],"participle":["fallen"],"level":"A2","position":47},
{"base":"cut","fr":"couper","past":["cut"],"participle":["cut"],"level":"A1","position":48},
{"base":"sell","fr":"vendre","past":["sold"],"participle":["sold"],"level":"A1","position":49},
{"base":"break","fr":"casser","past":["broke"],"participle":["broken"],"level":"A1","position":50},
{"base":"eat","fr":"manger","past":["ate"],"participle":["eaten"],"level":"A1","position":51},
{"base":"drink","fr":"boire","past":["drank"],"participle":["drunk"],"level":"A1","position":52},
{"base":"sleep","fr":"dormir","past":["slept"],"participle":["slept"],"level":"A1","position":53},
{"base":"drive","fr":"conduire","past":["drove"],"participle":["driven"],"level":"A2","position":54},
{"base":"wear","fr":"porter (un vêtement)","past":["wore"],"participle":["worn"],"level":"A1","position":55},
{"base":"choose","fr":"choisir","past":["chose"],"participle":["chosen"],"level":"A1","position":56},
{"base":"catch","fr":"attraper","past":["caught"],"participle":["caught"],"level":"A1","position":57},
{"base":"draw","fr":"dessiner","past":["drew"],"participle":["drawn"],"level":"A1","position":58},
{"base":"fly","fr":"voler (dans les airs)","past":["flew"],"participle":["flown"],"level":"A1","position":59},
{"base":"forget","fr":"oublier","past":["forgot"],"participle":["forgotten"],"level":"A1","position":60},
{"base":"sing","fr":"chanter","past":["sang"],"participle":["sung"],"level":"A1","position":61},
{"base":"swim","fr":"nager","past":["swam"],"participle":["swum"],"level":"A1","position":62},
{"base":"throw","fr":"lancer","past":["threw"],"participle":["thrown"],"level":"A2","position":63},
{"base":"wake","fr":"se réveiller","past":["woke"],"participle":["woken"],"level":"B1","position":64},
{"base":"cost","fr":"coûter","past":["cost"],"participle":["cost"],"level":"A2","position":65},
{"base":"hurt","fr":"blesser","past":["hurt"],"participle":["hurt"],"level":"A1","position":66},
{"base":"hit","fr":"frapper","past":["hit"],"participle":["hit"],"level":"A2","position":67},
{"base":"shut","fr":"fermer","past":["shut"],"participle":["shut"],"level":"A2","position":68},
{"base":"lend","fr":"prêter","past":["lent"],"participle":["lent"],"level":"A2","position":69},
{"base":"steal","fr":"voler (dérober)","past":["stole"],"participle":["stolen"],"level":"A2","position":70},
{"base":"hide","fr":"cacher","past":["hid"],"participle":["hidden"],"level":"A1","position":71},
{"base":"ride","fr":"monter (à vélo, à cheval)","past":["rode"],"participle":["ridden"],"level":"A1","position":72},
{"base":"rise","fr":"s'élever","past":["rose"],"participle":["risen"],"level":"B1","position":73},
{"base":"ring","fr":"sonner","past":["rang"],"participle":["rung"],"level":"A1","position":74},
{"base":"fight","fr":"se battre","past":["fought"],"participle":["fought"],"level":"B1","position":75},
{"base":"feed","fr":"nourrir","past":["fed"],"participle":["fed"],"level":"B1","position":76},
{"base":"shake","fr":"secouer","past":["shook"],"participle":["shaken"],"level":"B1","position":77},
{"base":"bite","fr":"mordre","past":["bit"],"participle":["bitten"],"level":"B1","position":78},
{"base":"blow","fr":"souffler","past":["blew"],"participle":["blown"],"level":"A1","position":79},
{"base":"freeze","fr":"geler","past":["froze"],"participle":["frozen"],"level":"A2","position":80}
]$contenu$::jsonb
);

-- Historique attendu par « supabase db push ».
create schema if not exists supabase_migrations;
create table if not exists supabase_migrations.schema_migrations (version text primary key);
alter table supabase_migrations.schema_migrations
  add column if not exists statements text[], add column if not exists name text;
insert into supabase_migrations.schema_migrations (version, name) values
  ('20261223090000', 'foundations'),
  ('20261223090100', 'vocabulary'),
  ('20261223090200', 'review'),
  ('20261223090300', 'grammar_and_exercises'),
  ('20261223090400', 'assessment'),
  ('20261223090500', 'ai'),
  ('20261223090600', 'progress_and_sync'),
  ('20261223090700', 'access_rules'),
  ('20261224090000', 'vocabulary_module'),
  ('20261224090100', 'placement_test'),
  ('20261225090000', 'spaced_review'),
  ('20261226090000', 'grammar_module'),
  ('20261227090000', 'user_feedback'),
  ('20261228090000', 'trial_accounts');

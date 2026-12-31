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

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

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

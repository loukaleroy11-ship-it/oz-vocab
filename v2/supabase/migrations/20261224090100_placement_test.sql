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

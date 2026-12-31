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

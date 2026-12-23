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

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

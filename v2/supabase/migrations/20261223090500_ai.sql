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

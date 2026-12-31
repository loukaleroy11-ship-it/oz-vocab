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

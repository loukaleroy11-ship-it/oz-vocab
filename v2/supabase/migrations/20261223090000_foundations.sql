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

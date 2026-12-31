-- Essai sans compte : Supabase crée un compte « anonyme », avec les mêmes règles
-- d'accès que les autres. Il devient un vrai compte si la personne ajoute son e-mail.

-- Efface les essais que personne n'a ouverts depuis 30 jours, par petits lots.
create function private.delete_abandoned_trials(batch integer default 100) returns void
language sql security definer set search_path = '' as $$
  delete from auth.users where id in (
    select u.id from auth.users u
    where u.is_anonymous
      and u.created_at < now() - interval '30 days'
      and not exists (
        select 1 from auth.sessions s
        where s.user_id = u.id
          and coalesce(s.refreshed_at at time zone 'utc', s.created_at) > now() - interval '30 days'
      )
    limit batch
    for update skip locked
  )
$$;

-- Garde-fou contre les robots, en plus de la limite de Supabase par adresse IP :
-- au-delà de 200 essais en 24 heures, on refuse les suivants pour protéger la base.
create function private.guard_trials() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if (select count(*) from auth.users
      where is_anonymous and created_at > now() - interval '1 day') > 200 then
    raise exception 'Trop d''essais ouverts aujourd''hui' using errcode = '54000';
  end if;
  perform private.delete_abandoned_trials();
  return null;
end $$;

create trigger on_trial_created after insert on auth.users
  for each row when (new.is_anonymous) execute function private.guard_trials();

revoke execute on function private.delete_abandoned_trials(integer), private.guard_trials()
from public, anon, authenticated;

-- Ménage chaque nuit, là où le planificateur existe. Sinon, le déclencheur ci-dessus suffit.
do $$ begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.schedule(
      'effacer-les-essais-abandonnes', '17 3 * * *', 'select private.delete_abandoned_trials(1000)'
    );
  end if;
exception when others then
  raise notice 'Ménage de nuit non programmé : %', sqlerrm;
end $$;

-- L'administration distingue les avis laissés pendant un essai.
create or replace function public.list_feedback()
returns table (id uuid, author text, kind text, message text, page text, device text, created_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'Réservé à l''administration' using errcode = '42501';
  end if;
  return query
    select f.id,
      case when u.is_anonymous then coalesce(p.display_name, 'Sans prénom') || ' (essai sans compte)'
        else p.display_name end,
      f.kind, f.message, f.page, f.device, f.created_at
    from public.user_feedback f
    join public.profiles p on p.id = f.user_id
    join auth.users u on u.id = f.user_id
    order by f.created_at desc
    limit 500;
end $$;

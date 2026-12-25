-- Avis envoyés depuis l'application. Chacun ne lit que les siens ; l'administration les lit tous.

create table public.user_feedback (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  kind text not null check (kind in ('bug', 'content', 'idea', 'other')),
  message text not null check (char_length(message) between 3 and 2000),
  page text check (char_length(page) <= 200),
  device text check (char_length(device) <= 300),
  created_at timestamptz not null default now()
);
create index user_feedback_user on public.user_feedback (user_id, created_at desc);
create index user_feedback_recent on public.user_feedback (created_at desc);

alter table public.user_feedback enable row level security;
grant select on public.user_feedback to authenticated;
grant all on public.user_feedback to service_role;
create policy "lire ses donnees" on public.user_feedback for select to authenticated
  using (user_id = (select auth.uid()));

create function private.is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.user_roles
    where user_id = (select auth.uid()) and role = 'admin'
  )
$$;

-- Seule porte d'entrée : l'auteur vient de la session, avec 20 avis par jour au plus.
create function public.send_feedback(kind text, message text, page text, device text) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid();
begin
  if me is null then
    raise exception 'Connexion requise' using errcode = '42501';
  end if;
  -- Verrou : deux envois simultanés ne contournent pas la limite.
  perform 1 from public.profiles p where p.id = me for update;
  if (select count(*) from public.user_feedback f
      where f.user_id = me and f.created_at > now() - interval '1 day') >= 20 then
    raise exception 'Trop d''avis envoyés' using errcode = '54000';
  end if;
  insert into public.user_feedback (user_id, kind, message, page, device)
  values (me, send_feedback.kind, btrim(send_feedback.message),
    nullif(left(send_feedback.page, 200), ''), nullif(left(send_feedback.device, 300), ''));
end $$;

create function public.list_feedback()
returns table (id uuid, author text, kind text, message text, page text, device text, created_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'Réservé à l''administration' using errcode = '42501';
  end if;
  return query
    select f.id, p.display_name, f.kind, f.message, f.page, f.device, f.created_at
    from public.user_feedback f
    join public.profiles p on p.id = f.user_id
    order by f.created_at desc
    limit 500;
end $$;

revoke execute on function
  private.is_admin(), public.send_feedback(text, text, text, text), public.list_feedback()
from public, anon;
grant execute on function
  public.send_feedback(text, text, text, text), public.list_feedback()
to authenticated;

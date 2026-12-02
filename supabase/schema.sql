-- Nyumba Dashboard database (Supabase project: nyumba-dashboard)
-- One table holds every record. Each row belongs to the signed-in user who wrote it,
-- and row level security stops anyone reading or changing another account's rows.
create table public.records (
  owner uuid not null default auth.uid() references auth.users(id) on delete cascade,
  id text not null,
  collection text not null check (collection in ('locations','units','tenants','payments','costs','settings')),
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (owner, id)
);
create index records_owner_collection_idx on public.records (owner, collection);

alter table public.records enable row level security;
create policy "Own rows: read"   on public.records for select to authenticated using ((select auth.uid()) = owner);
create policy "Own rows: insert" on public.records for insert to authenticated with check ((select auth.uid()) = owner);
create policy "Own rows: update" on public.records for update to authenticated using ((select auth.uid()) = owner) with check ((select auth.uid()) = owner);
create policy "Own rows: delete" on public.records for delete to authenticated using ((select auth.uid()) = owner);

revoke all on public.records from anon;
grant select, insert, update, delete on public.records to authenticated;

create or replace function public.touch_updated_at() returns trigger language plpgsql set search_path = '' as $$
begin new.updated_at = now(); return new; end $$;
create trigger records_touch before update on public.records for each row execute function public.touch_updated_at();

alter table public.records replica identity full;
alter publication supabase_realtime add table public.records;

-- Single-owner sign-in: the app asks only for a password and signs in to this one account.
create or replace function public.owner_exists() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from auth.users where email = 'owner@nyumba-dashboard.app');
$$;

-- Creates the owner account the first time the app is opened, then refuses.
create or replace function public.setup_owner(new_password text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := gen_random_uuid();
  em text := 'owner@nyumba-dashboard.app';
begin
  if new_password is null or length(new_password) < 8 then
    raise exception 'Password must be at least 8 characters';
  end if;
  perform pg_advisory_xact_lock(735301);
  if exists (select 1 from auth.users where email = em) then
    return false;
  end if;
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
    confirmation_token, recovery_token, email_change_token_new, email_change)
  values ('00000000-0000-0000-0000-000000000000', uid, 'authenticated', 'authenticated', em,
    extensions.crypt(new_password, extensions.gen_salt('bf')), now(),
    '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb, now(), now(), '', '', '', '');
  insert into auth.identities (user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  values (uid, uid::text, jsonb_build_object('sub', uid::text, 'email', em, 'email_verified', true), 'email', now(), now(), now());
  return true;
end $$;

revoke all on function public.owner_exists() from public;
revoke all on function public.setup_owner(text) from public;
grant execute on function public.owner_exists() to anon, authenticated;
grant execute on function public.setup_owner(text) to anon;

-- To reset a forgotten password, run in the Supabase SQL editor:
-- update auth.users set encrypted_password = extensions.crypt('NEW-PASSWORD', extensions.gen_salt('bf'))
--   where email = 'owner@nyumba-dashboard.app';

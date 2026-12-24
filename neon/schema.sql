-- Nyumba Dashboard database (Neon project: nyumba-dashboard, Frankfurt).
-- Needs Neon Auth and the Data API turned on for the database, which create the
-- auth.uid() function and the authenticated / anonymous roles used below.
-- One table holds every record. Each row belongs to the signed-in user who wrote it,
-- and row level security stops anyone reading or changing another account's rows.
create table public.records (
  owner uuid not null default auth.uid(),
  id text not null,
  collection text not null check (collection in ('locations','units','tenants','payments','costs','settings')),
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (owner, id)
);
create index records_owner_collection_idx on public.records (owner, collection);
create index records_updated_idx on public.records (owner, updated_at);

alter table public.records enable row level security;
create policy "Own rows: read"   on public.records for select to authenticated using ((select auth.uid()) = owner);
create policy "Own rows: insert" on public.records for insert to authenticated with check ((select auth.uid()) = owner);
create policy "Own rows: update" on public.records for update to authenticated using ((select auth.uid()) = owner) with check ((select auth.uid()) = owner);
create policy "Own rows: delete" on public.records for delete to authenticated using ((select auth.uid()) = owner);

revoke all on public.records from public, anonymous;
grant usage on schema public to authenticated, anonymous;
grant select, insert, update, delete on public.records to authenticated;

create or replace function public.touch_updated_at() returns trigger language plpgsql set search_path = '' as $$
begin new.updated_at = now(); return new; end $$;
create trigger records_touch before update on public.records for each row execute function public.touch_updated_at();

-- Single-owner sign-in: the app asks only for a password and signs in to this one account.
create or replace function public.owner_exists() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from neon_auth."user" where email = 'owner@nyumba-dashboard.app');
$$;
revoke all on function public.owner_exists() from public;
grant execute on function public.owner_exists() to anonymous, authenticated;

-- Called on every sign-in. Rows whose owner account no longer exists (imported from
-- Supabase, or left after a password reset) move to the signed-in owner.
create or replace function public.claim_imported_rows() returns integer
language plpgsql security definer set search_path = '' as $$
declare n integer;
begin
  if auth.uid() is null or not exists (select 1 from neon_auth."user" u where u.id = auth.uid() and u.email = 'owner@nyumba-dashboard.app') then
    return 0;
  end if;
  update public.records r set owner = auth.uid()
  where r.owner <> auth.uid() and not exists (select 1 from neon_auth."user" u where u.id = r.owner);
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.claim_imported_rows() from public;
grant execute on function public.claim_imported_rows() to authenticated;

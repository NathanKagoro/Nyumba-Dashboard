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

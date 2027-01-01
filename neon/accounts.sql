-- Nyumba Dashboard: landlord accounts, invites and admin.
-- Runs after schema.sql. Nobody gets an account without an approved invite:
--   1. A landlord sends a request from the front page (request_access). No account is made.
--   2. An admin approves it (admin_approve), which creates a private invite link.
--   3. The landlord opens the link and chooses a password. Neon Auth asks the authhook
--      function before creating the account, and it only allows approved invite emails.
--   4. On first sign-in, join_account() turns the approved request into an account.
-- Records can only be read or written by an account that is active, so an admin can pause one.

-- features: switches for what the account sees. A missing switch counts as on. maxUnits null means no limit.
create table if not exists public.accounts (
  user_id uuid primary key,
  name text,
  email text,
  phone text,
  status text not null default 'active' check (status in ('active','suspended')),
  features jsonb not null default '{}'::jsonb,
  note text,
  created_at timestamptz not null default now()
);
alter table public.accounts enable row level security;
drop policy if exists "Own account: read" on public.accounts;
create policy "Own account: read" on public.accounts for select to authenticated using ((select auth.uid()) = user_id);
revoke all on public.accounts from public, anonymous, authenticated;
grant select on public.accounts to authenticated;

create table if not exists public.admins (email text primary key);
alter table public.admins enable row level security;
revoke all on public.admins from public, anonymous, authenticated;

create table if not exists public.access_requests (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  email text not null,
  phone text,
  units integer,
  message text,
  status text not null default 'pending' check (status in ('pending','approved','declined','joined')),
  features jsonb not null default '{}'::jsonb,
  invite_code text unique,
  invite_expires timestamptz,
  user_id uuid,
  created_at timestamptz not null default now(),
  approved_at timestamptz,
  joined_at timestamptz
);
create index if not exists access_requests_email_idx on public.access_requests (lower(email));
alter table public.access_requests enable row level security;
revoke all on public.access_requests from public, anonymous, authenticated;

-- helpers
create or replace function public.my_email() returns text
language sql stable security definer set search_path = '' as $$
  select lower(u.email) from neon_auth."user" u where u.id = auth.uid();
$$;
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.admins a where lower(a.email) = public.my_email());
$$;
create or replace function public.active_account() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.accounts a where a.user_id = auth.uid() and a.status = 'active');
$$;

-- records: own rows, and only while the account is active
drop policy if exists "Own rows: read"   on public.records;
drop policy if exists "Own rows: insert" on public.records;
drop policy if exists "Own rows: update" on public.records;
drop policy if exists "Own rows: delete" on public.records;
create policy "Own rows: read"   on public.records for select to authenticated using ((select auth.uid()) = owner and (select public.active_account()));
create policy "Own rows: insert" on public.records for insert to authenticated with check ((select auth.uid()) = owner and (select public.active_account()));
create policy "Own rows: update" on public.records for update to authenticated using ((select auth.uid()) = owner and (select public.active_account())) with check ((select auth.uid()) = owner);
create policy "Own rows: delete" on public.records for delete to authenticated using ((select auth.uid()) = owner and (select public.active_account()));

-- The old single-owner helper no longer moves anything: with many landlords,
-- handing "orphaned" rows to one account could leak another landlord's data.
create or replace function public.claim_imported_rows() returns integer
language sql security definer set search_path = '' as $$ select 0 $$;

-- 1. front page: ask for access (no account is created)
create or replace function public.request_access(p_name text, p_email text, p_phone text, p_units integer, p_message text)
returns text language plpgsql security definer set search_path = '' as $$
declare em text := lower(trim(coalesce(p_email,'')));
begin
  if length(trim(coalesce(p_name,''))) < 2 or length(p_name) > 120 then raise exception 'Enter your name'; end if;
  if em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(em) > 200 then raise exception 'Enter a valid email address'; end if;
  if length(coalesce(p_phone,'')) > 40 or length(coalesce(p_message,'')) > 1000 then raise exception 'That is too long'; end if;
  if (select count(*) from public.access_requests where created_at > now() - interval '1 hour') > 40 then
    raise exception 'Too many requests right now. Try again in an hour.'; end if;
  if exists (select 1 from public.accounts a where lower(a.email) = em) then return 'exists'; end if;
  if exists (select 1 from public.access_requests r where lower(r.email) = em and r.status in ('pending','approved')) then
    update public.access_requests set name = trim(p_name), phone = nullif(trim(coalesce(p_phone,'')),''), units = p_units,
      message = nullif(trim(coalesce(p_message,'')),'') where lower(email) = em and status = 'pending';
    return 'pending';
  end if;
  insert into public.access_requests (name, email, phone, units, message)
  values (trim(p_name), em, nullif(trim(coalesce(p_phone,'')),''), p_units, nullif(trim(coalesce(p_message,'')),''));
  return 'ok';
end $$;

-- 3. invite link: who is it for (only for approved, unexpired invites)
create or replace function public.check_invite(p_code text)
returns table (name text, email text) language sql stable security definer set search_path = '' as $$
  select r.name, r.email from public.access_requests r
  where r.invite_code = p_code and r.status = 'approved' and (r.invite_expires is null or r.invite_expires > now());
$$;

-- used by the authhook function before an account is created
create or replace function public.invite_allows(p_email text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.access_requests r where lower(r.email) = lower(p_email)
    and r.status = 'approved' and (r.invite_expires is null or r.invite_expires > now()));
$$;

-- 4. first sign-in: turn the approved request into an account
create or replace function public.join_account() returns boolean
language plpgsql security definer set search_path = '' as $$
declare em text := public.my_email(); r public.access_requests;
begin
  if auth.uid() is null then return false; end if;
  if exists (select 1 from public.accounts where user_id = auth.uid()) then return true; end if;
  select * into r from public.access_requests where lower(email) = em and status = 'approved' order by approved_at desc limit 1;
  if r.id is null then return false; end if;
  insert into public.accounts (user_id, name, email, phone, features) values (auth.uid(), r.name, em, r.phone, r.features);
  update public.access_requests set status = 'joined', user_id = auth.uid(), joined_at = now() where id = r.id;
  return true;
end $$;

create or replace function public.my_account() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('exists', a.user_id is not null, 'status', a.status, 'features', coalesce(a.features,'{}'::jsonb),
    'name', a.name, 'email', coalesce(a.email, public.my_email()), 'admin', public.is_admin())
  from (select 1) x left join public.accounts a on a.user_id = auth.uid();
$$;

-- admin
create or replace function public.admin_requests() returns setof jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'Not allowed'; end if;
  return query select to_jsonb(r) from public.access_requests r
    order by case r.status when 'pending' then 0 when 'approved' then 1 else 2 end, r.created_at desc;
end $$;

create or replace function public.admin_approve(p_id uuid, p_features jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.access_requests;
begin
  if not public.is_admin() then raise exception 'Not allowed'; end if;
  update public.access_requests set status = 'approved', features = coalesce(p_features,'{}'::jsonb), approved_at = now(),
    invite_code = coalesce(invite_code, replace(gen_random_uuid()::text,'-','')), invite_expires = now() + interval '30 days'
  where id = p_id and status in ('pending','approved','declined') returning * into r;
  if r.id is null then raise exception 'Request not found'; end if;
  return to_jsonb(r);
end $$;

create or replace function public.admin_invite(p_name text, p_email text, p_phone text, p_features jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.access_requests; em text := lower(trim(p_email));
begin
  if not public.is_admin() then raise exception 'Not allowed'; end if;
  if em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Enter a valid email address'; end if;
  if exists (select 1 from public.accounts a where lower(a.email) = em) then raise exception 'That email already has an account'; end if;
  select * into r from public.access_requests where lower(email) = em and status in ('pending','approved') limit 1;
  if r.id is null then
    insert into public.access_requests (name, email, phone) values (trim(p_name), em, nullif(trim(coalesce(p_phone,'')),'')) returning * into r;
  end if;
  return public.admin_approve(r.id, p_features);
end $$;

create or replace function public.admin_decline(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'Not allowed'; end if;
  update public.access_requests set status = 'declined', invite_code = null, invite_expires = null where id = p_id and status <> 'joined';
end $$;

create or replace function public.admin_accounts() returns setof jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'Not allowed'; end if;
  return query select to_jsonb(a) || jsonb_build_object(
      'units', (select count(*) from public.records x where x.owner = a.user_id and x.collection = 'units'),
      'tenants', (select count(*) from public.records x where x.owner = a.user_id and x.collection = 'tenants' and coalesce(x.data->>'active','true') <> 'false'),
      'last_change', (select max(x.updated_at) from public.records x where x.owner = a.user_id))
    from public.accounts a order by a.created_at;
end $$;

create or replace function public.admin_update_account(p_user_id uuid, p_status text, p_features jsonb, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'Not allowed'; end if;
  if p_user_id = auth.uid() and p_status = 'suspended' then raise exception 'You cannot pause your own account'; end if;
  update public.accounts set status = coalesce(p_status, status), features = coalesce(p_features, features), note = coalesce(p_note, note)
  where user_id = p_user_id;
end $$;

revoke all on function public.my_email(), public.is_admin(), public.active_account(), public.claim_imported_rows(),
  public.request_access(text,text,text,integer,text), public.check_invite(text), public.invite_allows(text), public.join_account(),
  public.my_account(), public.admin_requests(), public.admin_approve(uuid,jsonb), public.admin_invite(text,text,text,jsonb),
  public.admin_decline(uuid), public.admin_accounts(), public.admin_update_account(uuid,text,jsonb,text) from public;
grant execute on function public.request_access(text,text,text,integer,text), public.check_invite(text) to anonymous, authenticated;
grant execute on function public.active_account(), public.my_email(), public.is_admin(), public.claim_imported_rows(), public.join_account(),
  public.my_account(), public.admin_requests(), public.admin_approve(uuid,jsonb), public.admin_invite(text,text,text,jsonb),
  public.admin_decline(uuid), public.admin_accounts(), public.admin_update_account(uuid,text,jsonb,text) to authenticated;
-- invite_allows is only for the authhook function, which connects as the database owner.

-- Phone sign-in (added 2027-01-01). Numbers are compared as 255XXXXXXXXX.
create or replace function public.norm_phone(p text) returns text language sql immutable set search_path = '' as $$
  select case when d = '' then null when d like '00%' then substr(d, 3) when d like '0%' then '255' || substr(d, 2)
    when length(d) = 9 then '255' || d else d end
  from (select regexp_replace(coalesce(p, ''), '[^0-9]', '', 'g') as d) x;
$$;
create unique index if not exists accounts_phone_idx on public.accounts (public.norm_phone(phone)) where public.norm_phone(phone) is not null;
create or replace function public.login_email(p_phone text) returns text language sql stable security definer set search_path = '' as $$
  select a.email from public.accounts a
  where public.norm_phone(p_phone) is not null and length(public.norm_phone(p_phone)) >= 10
    and public.norm_phone(a.phone) = public.norm_phone(p_phone) and a.status = 'active' limit 1;
$$;
grant execute on function public.login_email(text) to anonymous, authenticated;
-- join_account copies the phone from the approved request; admin_update_account takes p_phone; my_account returns phone.
update public.accounts set phone = '0758808876' where email = 'owner@nyumba-dashboard.app';

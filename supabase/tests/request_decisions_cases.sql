-- Disposable local PostgreSQL only. No customer data.
-- Decisions on status requests, account merges and extra-profile requests:
-- who may decide, that a request is decided once, and what a merge refuses.
-- Self-contained: run this file's fixture part, then from sql/
-- account_merge_requests.sql, profile_creation_limits.sql,
-- fix_user_roles_updated_at.sql, request_decisions_guard.sql (twice), then the
-- cases. The runner splits the file at the line "-- CASES".
create schema if not exists auth;
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role; end if;
end;
$$;
create table auth.users (
  id uuid primary key,
  email text,
  phone text unique,
  phone_confirmed_at timestamptz,
  updated_at timestamptz not null default now()
);
create table auth.identities (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  provider_id text not null,
  provider text not null,
  identity_data jsonb,
  last_sign_in_at timestamptz,
  created_at timestamptz,
  updated_at timestamptz,
  unique (provider_id, provider)
);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('test.uid', true), '')::uuid
$$;
grant usage on schema auth to anon, authenticated;

create table public.user_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  email text,
  phone text,
  full_name text,
  company_name text,
  account_type text not null default 'user',
  updated_at timestamptz not null default now(),
  last_seen_at timestamptz
);
create table public.user_roles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'user',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table public.casting_agent_applications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'rejected')),
  requested_account_type text not null default 'casting_agent',
  comment text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  decided_at timestamptz,
  decided_by uuid references auth.users(id) on delete set null
);
create unique index casting_agent_applications_one_pending_idx
  on public.casting_agent_applications (user_id) where status = 'pending';
create function public.normalize_account_type(p_value text) returns text
language sql immutable as $$
  select case lower(btrim(coalesce(p_value, '')))
    when 'casting_director' then 'casting_director'
    when 'casting_agent' then 'casting_agent'
    when 'brand_client' then 'brand_client'
    when 'agency' then 'agency'
    else 'user'
  end
$$;
create function public.current_user_is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.user_roles
                 where user_id = auth.uid() and lower(role) = 'admin')
$$;

create table public.profiles (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users(id) on delete cascade,
  full_name text
);
create table public.selection_chats (
  id uuid primary key default gen_random_uuid(),
  model_user_id uuid,
  agent_user_id uuid
);
create table public.selection_chat_messages (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid
);
create table public.app_notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid
);
create table public.push_device_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users(id) on delete cascade
);

-- CASES
-- The helpers and accounts are committed first: every scenario below runs in
-- its own transaction and is rolled back.
begin;
create or replace function public.case_expect(p_ok boolean, p_name text)
returns void language plpgsql as $$
begin
  if p_ok is not true then
    raise exception 'CASE FAILED: %', p_name;
  end if;
end;
$$;
create or replace function public.case_refused(p_sql text, p_reason text)
returns boolean language plpgsql as $$
begin
  execute p_sql;
  return false;
exception when others then
  if sqlerrm ilike '%' || p_reason || '%' then
    return true;
  end if;
  raise exception 'CASE FAILED: refused for another reason: %', sqlerrm;
end;
$$;

-- Accounts: two admins, a requester with an e-mail sign-in, the owner of a
-- phone sign-in, an account that only typed that number into its details, an
-- applicant, and a requester who already signs in with another phone.
insert into auth.users(id, email, phone) values
  ('00000000-0000-4000-8000-000000000001', 'admin.one@example.invalid', null),
  ('00000000-0000-4000-8000-000000000002', 'admin.two@example.invalid', null),
  ('00000000-0000-4000-8000-000000000010', 'requester@example.invalid', null),
  ('00000000-0000-4000-8000-000000000011', null, '79990000011'),
  ('00000000-0000-4000-8000-000000000012', 'typed@example.invalid', null),
  ('00000000-0000-4000-8000-000000000013', 'has.phone@example.invalid', '79990000013'),
  ('00000000-0000-4000-8000-000000000020', 'applicant@example.invalid', null);
insert into public.user_roles(user_id, role) values
  ('00000000-0000-4000-8000-000000000001', 'admin'),
  ('00000000-0000-4000-8000-000000000002', 'Admin'),
  ('00000000-0000-4000-8000-000000000020', 'user');
insert into public.user_profiles(user_id, email, phone, full_name) values
  ('00000000-0000-4000-8000-000000000010', 'requester@example.invalid', null, 'Requester'),
  ('00000000-0000-4000-8000-000000000011', null, '+7 999 000-00-11', 'Phone Owner'),
  ('00000000-0000-4000-8000-000000000020', 'applicant@example.invalid', null, 'Applicant');
insert into public.profiles(id, user_id, full_name) values
  ('00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-000000000011', 'Model of the phone account');
insert into public.selection_chats(id, model_user_id, agent_user_id) values
  ('00000000-0000-4000-8000-0000000000c1', '00000000-0000-4000-8000-000000000011', '00000000-0000-4000-8000-000000000001');
insert into public.app_notifications(user_id) values ('00000000-0000-4000-8000-000000000011');
commit;

-- 0. What the script leaves installed.
select public.case_expect(
  has_function_privilege('authenticated',
    'public.admin_decide_casting_agent_application(uuid, boolean, text)', 'execute')
  and not has_function_privilege('anon',
    'public.admin_decide_casting_agent_application(uuid, boolean, text)', 'execute')
  and has_function_privilege('authenticated',
    'public.admin_decide_account_merge_request(uuid, boolean, text)', 'execute')
  and not has_function_privilege('anon',
    'public.admin_decide_account_merge_request(uuid, boolean, text)', 'execute')
  and not has_function_privilege('anon',
    'public.admin_merge_phone_into_email_account(text, text)', 'execute'),
  '0a a signed-in account may call the decisions, a guest may not; the manual merge is closed to guests');

-- 1. Status requests: who decides.
begin;
insert into public.casting_agent_applications(id, user_id, requested_account_type) values
  ('00000000-0000-4000-8000-000000000100', '00000000-0000-4000-8000-000000000020', 'brand_client');
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000020', true);
select public.case_expect(
  public.case_refused(
    $q$select public.admin_decide_casting_agent_application('00000000-0000-4000-8000-000000000100', true, '')$q$,
    'Only admins can decide casting agent applications'),
  '1a the applicant cannot approve their own request');
reset role;
select public.case_expect(
  (select status = 'pending' from public.casting_agent_applications
   where id = '00000000-0000-4000-8000-000000000100')
  and (select role = 'user' from public.user_roles
       where user_id = '00000000-0000-4000-8000-000000000020'),
  '1b a refused call changes nothing');
set local role anon;
select set_config('test.uid', '', true);
select public.case_expect(
  public.case_refused(
    $q$select public.admin_decide_casting_agent_application('00000000-0000-4000-8000-000000000100', true, '')$q$,
    'permission denied'),
  '1c a guest cannot call it at all');
rollback;

-- 2. Status requests: decided once.
begin;
insert into public.casting_agent_applications(id, user_id, requested_account_type) values
  ('00000000-0000-4000-8000-000000000100', '00000000-0000-4000-8000-000000000020', 'brand_client');
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000001', true);
select public.admin_decide_casting_agent_application('00000000-0000-4000-8000-000000000100', false, 'not now');
select set_config('test.uid', '00000000-0000-4000-8000-000000000002', true);
select public.case_expect(
  public.case_refused(
    $q$select public.admin_decide_casting_agent_application('00000000-0000-4000-8000-000000000100', true, '')$q$,
    'Pending request not found'),
  '2a an approval after a refusal is refused');
reset role;
select public.case_expect(
  (select status = 'rejected' and comment = 'not now'
          and decided_by = '00000000-0000-4000-8000-000000000001'
   from public.casting_agent_applications where id = '00000000-0000-4000-8000-000000000100')
  and (select role = 'user' from public.user_roles
       where user_id = '00000000-0000-4000-8000-000000000020')
  and (select account_type = 'user' from public.user_profiles
       where user_id = '00000000-0000-4000-8000-000000000020'),
  '2b the refusal stands: no role, no account type, the first decision kept');
rollback;

begin;
insert into public.casting_agent_applications(id, user_id, requested_account_type) values
  ('00000000-0000-4000-8000-000000000100', '00000000-0000-4000-8000-000000000020', 'brand_client');
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000001', true);
select public.admin_decide_casting_agent_application('00000000-0000-4000-8000-000000000100', true, '');
select set_config('test.uid', '00000000-0000-4000-8000-000000000002', true);
select public.case_expect(
  public.case_refused(
    $q$select public.admin_decide_casting_agent_application('00000000-0000-4000-8000-000000000100', false, '')$q$,
    'Pending request not found'),
  '2c a refusal after an approval is refused');
select public.case_expect(
  public.case_refused(
    $q$select public.admin_decide_casting_agent_application('00000000-0000-4000-8000-000000000100', true, '')$q$,
    'Pending request not found'),
  '2d a second approval is refused');
reset role;
select public.case_expect(
  (select status = 'approved' and decided_by = '00000000-0000-4000-8000-000000000001'
   from public.casting_agent_applications where id = '00000000-0000-4000-8000-000000000100')
  and (select role = 'casting_agent' from public.user_roles
       where user_id = '00000000-0000-4000-8000-000000000020')
  and (select account_type = 'brand_client' from public.user_profiles
       where user_id = '00000000-0000-4000-8000-000000000020'),
  '2e the approval stands: the client role and the requested account type');
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000001', true);
select public.case_expect(
  public.case_refused(
    $q$select public.admin_decide_casting_agent_application('00000000-0000-4000-8000-0000000001ff', true, '')$q$,
    'Pending request not found'),
  '2f an unknown request gets the same answer');
rollback;

-- 3. Status requests: an admin stays an admin.
begin;
insert into public.user_profiles(user_id, account_type) values
  ('00000000-0000-4000-8000-000000000002', 'user');
insert into public.casting_agent_applications(id, user_id, requested_account_type) values
  ('00000000-0000-4000-8000-000000000101', '00000000-0000-4000-8000-000000000002', 'agency');
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000001', true);
select public.admin_decide_casting_agent_application('00000000-0000-4000-8000-000000000101', true, '');
reset role;
select public.case_expect(
  (select role = 'Admin' from public.user_roles
   where user_id = '00000000-0000-4000-8000-000000000002')
  and (select status = 'approved' from public.casting_agent_applications
       where id = '00000000-0000-4000-8000-000000000101')
  and (select account_type = 'agency' from public.user_profiles
       where user_id = '00000000-0000-4000-8000-000000000002'),
  '3a approving an admin''s request keeps the admin role');
rollback;

-- 4. Merges: who decides, and decided once.
begin;
insert into public.account_merge_requests(id, requester_user_id, requested_phone, requester_email) values
  ('00000000-0000-4000-8000-000000000200', '00000000-0000-4000-8000-000000000010', '+7 999 000-00-11', 'requester@example.invalid');
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000010', true);
select public.case_expect(
  public.case_refused(
    $q$select public.admin_decide_account_merge_request('00000000-0000-4000-8000-000000000200', true, '')$q$,
    'Only admins can decide account merge requests'),
  '4a the requester cannot approve their own merge');
select set_config('test.uid', '00000000-0000-4000-8000-000000000001', true);
select public.admin_decide_account_merge_request('00000000-0000-4000-8000-000000000200', false, 'no');
select set_config('test.uid', '00000000-0000-4000-8000-000000000002', true);
select public.case_expect(
  public.case_refused(
    $q$select public.admin_decide_account_merge_request('00000000-0000-4000-8000-000000000200', true, '')$q$,
    'Pending request not found'),
  '4b an approval after a refusal is refused');
reset role;
select public.case_expect(
  (select status = 'rejected' and admin_note = 'no' from public.account_merge_requests
   where id = '00000000-0000-4000-8000-000000000200')
  and exists (select 1 from auth.users where id = '00000000-0000-4000-8000-000000000011' and phone = '79990000011')
  and (select phone is null from auth.users where id = '00000000-0000-4000-8000-000000000010')
  and (select user_id = '00000000-0000-4000-8000-000000000011' from public.profiles
       where id = '00000000-0000-4000-8000-0000000000a1'),
  '4c the refused merge left both accounts as they were');
rollback;

-- 5. Merges: an approval moves the number and what the function carries over.
begin;
insert into public.account_merge_requests(id, requester_user_id, requested_phone, requester_email) values
  ('00000000-0000-4000-8000-000000000200', '00000000-0000-4000-8000-000000000010', '+7 999 000-00-11', 'requester@example.invalid');
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000001', true);
select public.admin_decide_account_merge_request('00000000-0000-4000-8000-000000000200', true, 'checked');
select set_config('test.uid', '00000000-0000-4000-8000-000000000002', true);
select public.case_expect(
  public.case_refused(
    $q$select public.admin_decide_account_merge_request('00000000-0000-4000-8000-000000000200', false, '')$q$,
    'Pending request not found'),
  '5a a refusal after an approval is refused');
reset role;
select public.case_expect(
  (select status = 'approved' and admin_note = 'checked'
          and decided_by = '00000000-0000-4000-8000-000000000001'
   from public.account_merge_requests where id = '00000000-0000-4000-8000-000000000200'),
  '5b the request keeps the first decision');
select public.case_expect(
  (select phone = '79990000011' and phone_confirmed_at is not null
   from auth.users where id = '00000000-0000-4000-8000-000000000010'),
  '5c the sign-in phone is stored as digits only');
select public.case_expect(
  not exists (select 1 from auth.users where id = '00000000-0000-4000-8000-000000000011')
  and not exists (select 1 from public.user_profiles where user_id = '00000000-0000-4000-8000-000000000011'),
  '5d the previous account is gone');
select public.case_expect(
  (select user_id = '00000000-0000-4000-8000-000000000010' from public.profiles
   where id = '00000000-0000-4000-8000-0000000000a1')
  and (select model_user_id = '00000000-0000-4000-8000-000000000010' from public.selection_chats
       where id = '00000000-0000-4000-8000-0000000000c1')
  and (select count(*) = 1 from public.app_notifications
       where user_id = '00000000-0000-4000-8000-000000000010'),
  '5e its profiles, selection chats and notifications moved to the requester');
select public.case_expect(
  (select phone = '+7 999 000-00-11' from public.user_profiles
   where user_id = '00000000-0000-4000-8000-000000000010'),
  '5f the account details show the number as it was asked for');
rollback;

-- 6. Merges: what is refused, with nothing changed.
begin;
insert into public.user_profiles(user_id, phone) values
  ('00000000-0000-4000-8000-000000000012', '7 (999) 000 00 11');
insert into public.account_merge_requests(id, requester_user_id, requested_phone) values
  ('00000000-0000-4000-8000-000000000200', '00000000-0000-4000-8000-000000000010', '+7 999 000-00-11');
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000001', true);
select public.case_expect(
  public.case_refused(
    $q$select public.admin_decide_account_merge_request('00000000-0000-4000-8000-000000000200', true, '')$q$,
    'Several accounts match this phone'),
  '6a two accounts with the number: refused instead of picking one');
reset role;
select public.case_expect(
  (select status = 'pending' from public.account_merge_requests
   where id = '00000000-0000-4000-8000-000000000200')
  and (select count(*) = 2 from auth.users
       where id in ('00000000-0000-4000-8000-000000000011', '00000000-0000-4000-8000-000000000012'))
  and (select phone is null from auth.users where id = '00000000-0000-4000-8000-000000000010'),
  '6b the request still waits and no account was touched');
rollback;

begin;
insert into public.account_merge_requests(id, requester_user_id, requested_phone) values
  ('00000000-0000-4000-8000-000000000201', '00000000-0000-4000-8000-000000000010', 'no digits here'),
  ('00000000-0000-4000-8000-000000000202', '00000000-0000-4000-8000-000000000010', '+7 12');
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000001', true);
select public.case_expect(
  public.case_refused(
    $q$select public.admin_decide_account_merge_request('00000000-0000-4000-8000-000000000201', true, '')$q$,
    'Requested phone is invalid'),
  '6c a number without digits is refused');
select public.case_expect(
  public.case_refused(
    $q$select public.admin_decide_account_merge_request('00000000-0000-4000-8000-000000000202', true, '')$q$,
    'Requested phone is invalid'),
  '6d a number of a few digits is refused');
reset role;
select public.case_expect(
  (select count(*) = 7 from auth.users)
  and (select count(*) = 2 from public.account_merge_requests where status = 'pending'),
  '6e no account was deleted and both requests still wait');
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000001', true);
select public.admin_decide_account_merge_request('00000000-0000-4000-8000-000000000201', false, '');
reset role;
select public.case_expect(
  (select status = 'rejected' from public.account_merge_requests
   where id = '00000000-0000-4000-8000-000000000201'),
  '6f such a request can still be refused by the admin');
rollback;

begin;
update public.user_roles set role = 'admin'
where user_id = '00000000-0000-4000-8000-000000000020';
update auth.users set phone = '79990000020'
where id = '00000000-0000-4000-8000-000000000020';
insert into public.account_merge_requests(id, requester_user_id, requested_phone) values
  ('00000000-0000-4000-8000-000000000203', '00000000-0000-4000-8000-000000000010', '+7 999 000 00 20');
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000001', true);
select public.case_expect(
  public.case_refused(
    $q$select public.admin_decide_account_merge_request('00000000-0000-4000-8000-000000000203', true, '')$q$,
    'Cannot merge an admin account'),
  '6g the number of an admin account: refused');
reset role;
select public.case_expect(
  exists (select 1 from auth.users where id = '00000000-0000-4000-8000-000000000020' and phone = '79990000020')
  and (select status = 'pending' from public.account_merge_requests
       where id = '00000000-0000-4000-8000-000000000203'),
  '6h the admin account stays and the request still waits');
rollback;

begin;
insert into public.account_merge_requests(id, requester_user_id, requested_phone) values
  ('00000000-0000-4000-8000-000000000204', '00000000-0000-4000-8000-000000000013', '+7 999 000-00-11');
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000001', true);
select public.case_expect(
  public.case_refused(
    $q$select public.admin_decide_account_merge_request('00000000-0000-4000-8000-000000000204', true, '')$q$,
    'Target account already has another phone'),
  '6i the requester already signs in with another phone: refused');
reset role;
select public.case_expect(
  exists (select 1 from auth.users where id = '00000000-0000-4000-8000-000000000011' and phone = '79990000011')
  and (select status = 'pending' from public.account_merge_requests
       where id = '00000000-0000-4000-8000-000000000204'),
  '6j nothing changed');
rollback;

-- 7. Merges: the number belongs to nobody else.
begin;
insert into public.account_merge_requests(id, requester_user_id, requested_phone) values
  ('00000000-0000-4000-8000-000000000205', '00000000-0000-4000-8000-000000000010', '+7 (999) 555-44-33');
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000001', true);
select public.admin_decide_account_merge_request('00000000-0000-4000-8000-000000000205', true, '');
reset role;
select public.case_expect(
  (select phone = '79995554433' from auth.users where id = '00000000-0000-4000-8000-000000000010')
  and (select count(*) = 7 from auth.users)
  and (select status = 'approved' from public.account_merge_requests
       where id = '00000000-0000-4000-8000-000000000205'),
  '7a the number is written to the requester and nobody is deleted');
rollback;

-- 8. Extra-profile requests answer a second decision the same way.
begin;
insert into public.profile_slot_requests(id, user_id) values
  ('00000000-0000-4000-8000-000000000300', '00000000-0000-4000-8000-000000000020');
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000001', true);
select public.admin_decide_profile_slot_request('00000000-0000-4000-8000-000000000300', true, 1, '');
select set_config('test.uid', '00000000-0000-4000-8000-000000000002', true);
select public.case_expect(
  public.case_refused(
    $q$select public.admin_decide_profile_slot_request('00000000-0000-4000-8000-000000000300', false, 1, '')$q$,
    'Pending request not found'),
  '8a a second decision on an extra-profile request is refused');
reset role;
select public.case_expect(
  (select extra_slots = 1 from public.profile_slot_allowances
   where user_id = '00000000-0000-4000-8000-000000000020'),
  '8b one extra profile, not two');
rollback;

select 'request decisions cases passed' as result;

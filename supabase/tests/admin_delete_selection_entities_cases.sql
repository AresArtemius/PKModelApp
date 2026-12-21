-- Disposable local PostgreSQL only. No customer data.
-- Deleting selections and castings from the admin "Selection" screen: who may,
-- what goes with a deleted row and what stays.
-- Self-contained: run this file's fixture part, then
-- sql/admin_delete_selection_entities.sql twice, then the cases. The runner
-- splits the file at the line "-- CASES".
-- The links between the tables repeat what the hosted project answered on
-- 21.12.2026 (which rows are deleted together and where a link is cleared).
create schema if not exists auth;
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role; end if;
end;
$$;
create table auth.users (id uuid primary key, email text);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('test.uid', true), '')::uuid
$$;
create function auth.jwt() returns jsonb language sql stable as $$
  select coalesce(nullif(current_setting('test.jwt', true), ''), '{}')::jsonb
$$;
grant usage on schema auth to anon, authenticated, service_role;
grant execute on function auth.uid() to anon, authenticated, service_role;
grant execute on function auth.jwt() to anon, authenticated, service_role;

create table public.user_roles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'user'
);

create table public.castings (id uuid primary key, title text, created_by uuid);
create table public.casting_responses (
  id uuid primary key, casting_id uuid references public.castings(id) on delete cascade);
create table public.casting_response_status_history (
  id uuid primary key, casting_id uuid references public.castings(id) on delete cascade);
create table public.casting_chats (
  id uuid primary key, casting_id uuid references public.castings(id) on delete cascade);
create table public.casting_chat_messages (
  id uuid primary key, chat_id uuid references public.casting_chats(id) on delete cascade);
create table public.feed_project_disclosures (
  id uuid primary key, casting_id uuid references public.castings(id) on delete cascade);
create table public.posts (
  id uuid primary key, casting_id uuid references public.castings(id) on delete set null);

create table public.selections (id uuid primary key, title text, created_by uuid);
create table public.selection_items (
  id uuid primary key, selection_id uuid references public.selections(id) on delete cascade);
create table public.selection_private_details (
  selection_id uuid primary key references public.selections(id) on delete cascade);
create table public.selection_client_feedback (
  id uuid primary key, selection_id uuid references public.selections(id) on delete cascade);
create table public.selection_feedback_access_tokens (
  id uuid primary key, selection_id uuid references public.selections(id) on delete cascade);
create table public.selection_chats (
  id uuid primary key, selection_id uuid references public.selections(id) on delete cascade);
create table public.selection_chat_messages (
  id uuid primary key, chat_id uuid references public.selection_chats(id) on delete cascade);
create table public.selection_chat_contexts (
  chat_id uuid primary key references public.selection_chats(id) on delete cascade,
  selection_id uuid references public.selections(id) on delete cascade);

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
-- One line with the number of rows in every table, in a fixed order.
create or replace function public.case_counts() returns text
language sql security definer set search_path = public as $$
  select concat_ws(' ',
    'c=' || (select count(*) from castings),
    'cr=' || (select count(*) from casting_responses),
    'ch=' || (select count(*) from casting_response_status_history),
    'cc=' || (select count(*) from casting_chats),
    'cm=' || (select count(*) from casting_chat_messages),
    'fd=' || (select count(*) from feed_project_disclosures),
    'p=' || (select count(*) from posts),
    's=' || (select count(*) from selections),
    'si=' || (select count(*) from selection_items),
    'sp=' || (select count(*) from selection_private_details),
    'sf=' || (select count(*) from selection_client_feedback),
    'st=' || (select count(*) from selection_feedback_access_tokens),
    'sc=' || (select count(*) from selection_chats),
    'sm=' || (select count(*) from selection_chat_messages),
    'sx=' || (select count(*) from selection_chat_contexts))
$$;
grant execute on function public.case_expect(boolean, text) to anon, authenticated, service_role;
grant execute on function public.case_refused(text, text) to anon, authenticated, service_role;
grant execute on function public.case_counts() to anon, authenticated, service_role;

-- 01 admin · 20 ordinary account · 21 client who created the selection
insert into auth.users(id, email) values
  ('00000000-0000-4000-8000-000000000001', 'admin@example.invalid'),
  ('00000000-0000-4000-8000-000000000020', 'model@example.invalid'),
  ('00000000-0000-4000-8000-000000000021', 'client@example.invalid');
insert into public.user_roles(user_id, role) values
  ('00000000-0000-4000-8000-000000000001', 'Admin'),
  ('00000000-0000-4000-8000-000000000020', 'user'),
  ('00000000-0000-4000-8000-000000000021', 'casting_agent');

-- Two castings and two selections, each with one row in every table that
-- refers to it. The casting c1 and the selection s1 share one id on purpose.
insert into public.castings(id, title, created_by) values
  ('00000000-0000-4000-8000-0000000000e1', 'c1', '00000000-0000-4000-8000-000000000021'),
  ('00000000-0000-4000-8000-0000000000e2', 'c2', '00000000-0000-4000-8000-000000000021');
insert into public.selections(id, title, created_by) values
  ('00000000-0000-4000-8000-0000000000e1', 's1', '00000000-0000-4000-8000-000000000021'),
  ('00000000-0000-4000-8000-0000000000e3', 's2', '00000000-0000-4000-8000-000000000021');
insert into public.casting_responses
  select ('00000000-0000-4000-8000-00000000001' || n)::uuid, ('00000000-0000-4000-8000-0000000000e' || n)::uuid from (values ('1'), ('2')) v(n);
insert into public.casting_response_status_history
  select ('00000000-0000-4000-8000-00000000002' || n)::uuid, ('00000000-0000-4000-8000-0000000000e' || n)::uuid from (values ('1'), ('2')) v(n);
insert into public.casting_chats
  select ('00000000-0000-4000-8000-00000000003' || n)::uuid, ('00000000-0000-4000-8000-0000000000e' || n)::uuid from (values ('1'), ('2')) v(n);
insert into public.casting_chat_messages
  select ('00000000-0000-4000-8000-00000000004' || n)::uuid, ('00000000-0000-4000-8000-00000000003' || n)::uuid from (values ('1'), ('2')) v(n);
insert into public.feed_project_disclosures
  select ('00000000-0000-4000-8000-00000000005' || n)::uuid, ('00000000-0000-4000-8000-0000000000e' || n)::uuid from (values ('1'), ('2')) v(n);
insert into public.posts
  select ('00000000-0000-4000-8000-00000000006' || n)::uuid, ('00000000-0000-4000-8000-0000000000e' || n)::uuid from (values ('1'), ('2')) v(n);
insert into public.selection_items
  select ('00000000-0000-4000-8000-00000000007' || n)::uuid, ('00000000-0000-4000-8000-0000000000e' || n)::uuid from (values ('1'), ('3')) v(n);
insert into public.selection_private_details
  select ('00000000-0000-4000-8000-0000000000e' || n)::uuid from (values ('1'), ('3')) v(n);
insert into public.selection_client_feedback
  select ('00000000-0000-4000-8000-00000000008' || n)::uuid, ('00000000-0000-4000-8000-0000000000e' || n)::uuid from (values ('1'), ('3')) v(n);
insert into public.selection_feedback_access_tokens
  select ('00000000-0000-4000-8000-00000000009' || n)::uuid, ('00000000-0000-4000-8000-0000000000e' || n)::uuid from (values ('1'), ('3')) v(n);
insert into public.selection_chats
  select ('00000000-0000-4000-8000-000000000a0' || n)::uuid, ('00000000-0000-4000-8000-0000000000e' || n)::uuid from (values ('1'), ('3')) v(n);
insert into public.selection_chat_messages
  select ('00000000-0000-4000-8000-000000000b0' || n)::uuid, ('00000000-0000-4000-8000-000000000a0' || n)::uuid from (values ('1'), ('3')) v(n);
insert into public.selection_chat_contexts
  select ('00000000-0000-4000-8000-000000000a0' || n)::uuid, ('00000000-0000-4000-8000-0000000000e' || n)::uuid from (values ('1'), ('3')) v(n);

-- CASES
select public.case_expect(
  public.case_counts() = 'c=2 cr=2 ch=2 cc=2 cm=2 fd=2 p=2 s=2 si=2 sp=2 sf=2 st=2 sc=2 sm=2 sx=2',
  '0a the starting rows are in place');
select public.case_expect(
  has_function_privilege('authenticated', 'public.admin_delete_selection_entities(uuid[], uuid[])', 'execute'),
  '0b a signed-in account may call the function');

-- 1. Who is refused.
begin;
set local role authenticated;
select set_config('test.uid', '', true);
select public.case_expect(
  public.case_refused(
    $q$select public.admin_delete_selection_entities(
         array['00000000-0000-4000-8000-0000000000e1']::uuid[], '{}'::uuid[])$q$,
    'not_authenticated'),
  '1a a call without an account is refused');
select set_config('test.uid', '00000000-0000-4000-8000-000000000020', true);
select public.case_expect(
  public.case_refused(
    $q$select public.admin_delete_selection_entities(
         array['00000000-0000-4000-8000-0000000000e1']::uuid[], '{}'::uuid[])$q$,
    'not_allowed'),
  '1b an ordinary account is refused');
select set_config('test.uid', '00000000-0000-4000-8000-000000000021', true);
select public.case_expect(
  public.case_refused(
    $q$select public.admin_delete_selection_entities(
         array['00000000-0000-4000-8000-0000000000e1']::uuid[],
         array['00000000-0000-4000-8000-0000000000e1']::uuid[])$q$,
    'not_allowed'),
  '1c the client who created the selection and the casting is refused too');
rollback;
select public.case_expect(
  public.case_counts() = 'c=2 cr=2 ch=2 cc=2 cm=2 fd=2 p=2 s=2 si=2 sp=2 sf=2 st=2 sc=2 sm=2 sx=2',
  '1d nothing is deleted by the refused calls');

-- 2. Nothing named, or ids that are not there: no error and no change.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000001', true);
select public.admin_delete_selection_entities();
select public.admin_delete_selection_entities(null, null);
select public.admin_delete_selection_entities(
  array['00000000-0000-4000-8000-0000000000ff']::uuid[],
  array['00000000-0000-4000-8000-0000000000ff']::uuid[]);
select public.case_expect(
  public.case_counts() = 'c=2 cr=2 ch=2 cc=2 cm=2 fd=2 p=2 s=2 si=2 sp=2 sf=2 st=2 sc=2 sm=2 sx=2',
  '2 an empty call and unknown ids change nothing and raise no error');
rollback;

-- 3. A selection only. The casting with the same id stays.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000001', true);
select public.admin_delete_selection_entities(
  array['00000000-0000-4000-8000-0000000000e1']::uuid[], '{}'::uuid[]);
select public.case_expect(
  public.case_counts() = 'c=2 cr=2 ch=2 cc=2 cm=2 fd=2 p=2 s=1 si=1 sp=1 sf=1 st=1 sc=1 sm=1 sx=1',
  '3a a selection goes with its items, details, feedback, tokens and chats; castings are untouched');
reset role;
select public.case_expect(
  (select count(*) = 1 from public.selections where title = 's2')
  and (select count(*) = 1 from public.selection_items where selection_id = '00000000-0000-4000-8000-0000000000e3')
  and (select count(*) = 1 from public.castings where title = 'c1'),
  '3b the other selection and the casting with the same id are intact');
rollback;

-- 4. A casting only. The selection with the same id stays, the post lives on.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000001', true);
select public.admin_delete_selection_entities(
  '{}'::uuid[], array['00000000-0000-4000-8000-0000000000e1']::uuid[]);
select public.case_expect(
  public.case_counts() = 'c=1 cr=1 ch=1 cc=1 cm=1 fd=1 p=2 s=2 si=2 sp=2 sf=2 st=2 sc=2 sm=2 sx=2',
  '4a a casting goes with its responses, history, chats and disclosures; selections are untouched');
reset role;
select public.case_expect(
  (select count(*) = 1 from public.posts where casting_id is null)
  and (select count(*) = 1 from public.posts where casting_id = '00000000-0000-4000-8000-0000000000e2'),
  '4b the post of the deleted casting stays without the link, the other keeps it');
rollback;

-- 5. Several of both in one call, one of them already gone.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000001', true);
select public.admin_delete_selection_entities(
  array['00000000-0000-4000-8000-0000000000e1', '00000000-0000-4000-8000-0000000000e3',
        '00000000-0000-4000-8000-0000000000ff']::uuid[],
  array['00000000-0000-4000-8000-0000000000e2']::uuid[]);
select public.case_expect(
  public.case_counts() = 'c=1 cr=1 ch=1 cc=1 cm=1 fd=1 p=2 s=0 si=0 sp=0 sf=0 st=0 sc=0 sm=0 sx=0',
  '5 both selections and one casting are deleted in one call; the missing id is skipped');
rollback;

-- 6. One call is one transaction: a failure on the casting undoes the selection.
begin;
create function public.case_block_delete() returns trigger language plpgsql as $$
begin
  raise exception 'case_blocked';
end;
$$;
create trigger case_block_delete before delete on public.castings
  for each row execute function public.case_block_delete();
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000001', true);
select public.case_expect(
  public.case_refused(
    $q$select public.admin_delete_selection_entities(
         array['00000000-0000-4000-8000-0000000000e1']::uuid[],
         array['00000000-0000-4000-8000-0000000000e2']::uuid[])$q$,
    'case_blocked'),
  '6a a failure in the middle is an error for the caller');
select public.case_expect(
  public.case_counts() = 'c=2 cr=2 ch=2 cc=2 cm=2 fd=2 p=2 s=2 si=2 sp=2 sf=2 st=2 sc=2 sm=2 sx=2',
  '6b and the selection deleted before it is back: nothing is half-deleted');
rollback;

select public.case_expect(
  public.case_counts() = 'c=2 cr=2 ch=2 cc=2 cm=2 fd=2 p=2 s=2 si=2 sp=2 sf=2 st=2 sc=2 sm=2 sx=2',
  '7 the scenarios left the rows as they were');

select 'admin delete selection entities cases passed' as result;

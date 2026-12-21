-- Disposable local PostgreSQL only. No customer data.
-- The two action journals: who reads, writes, changes and deletes their rows,
-- who may clear them, and how the read mark of a chat message is set.
-- Self-contained: run this file's fixture part, then sql/admin_action_logs.sql,
-- sql/profile_action_logs.sql, sql/profile_action_logs_admin_only.sql,
-- sql/clear_action_audit_logs.sql and sql/profile_action_logs_read_marks.sql
-- (the last one twice), then the cases. The runner splits the file at the line
-- "-- CASES".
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
grant usage on schema auth to anon, authenticated, service_role;

create table public.user_roles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'user'
);
create function public.current_user_is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.user_roles
                 where user_id = auth.uid() and lower(role) = 'admin')
$$;
create table public.profiles (
  id uuid primary key,
  user_id uuid references auth.users(id) on delete cascade
);
-- As on the hosted project: a table created later is reachable by the API
-- roles, and only the row rules decide.
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;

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
-- How many rows a statement changed, for statements that are not refused
-- but must change nothing.
create or replace function public.case_changed(p_sql text)
returns integer language plpgsql as $$
declare
  v_count integer;
begin
  execute p_sql;
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;
grant execute on function public.case_expect(boolean, text) to anon, authenticated, service_role;
grant execute on function public.case_refused(text, text) to anon, authenticated, service_role;
grant execute on function public.case_changed(text) to anon, authenticated, service_role;

-- 01 admin · 20 model (recipient) · 21 client (sender) · 22 outsider
insert into auth.users(id, email) values
  ('00000000-0000-4000-8000-000000000001', 'admin@example.invalid'),
  ('00000000-0000-4000-8000-000000000020', 'model@example.invalid'),
  ('00000000-0000-4000-8000-000000000021', 'client@example.invalid'),
  ('00000000-0000-4000-8000-000000000022', 'outsider@example.invalid');
insert into public.user_roles(user_id, role) values
  ('00000000-0000-4000-8000-000000000001', 'admin'),
  ('00000000-0000-4000-8000-000000000020', 'user'),
  ('00000000-0000-4000-8000-000000000021', 'casting_agent'),
  ('00000000-0000-4000-8000-000000000022', 'user');
insert into public.profiles(id, user_id) values
  ('00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-000000000020');

-- CASES
-- The journal rows. b1, b2: two messages of chat-1 from the client to the
-- model. b3: the model's own message in chat-1. b4: a message of chat-2 to
-- the model. b5: a message of chat-1 addressed to the outsider. b6: an
-- invitation that carries the same text. b7: a message of chat-1 to the model
-- that was read before. b8: a failed message of chat-1 to the model.
-- b9: an entry of chat-1 that the model addressed to themselves. ba: a
-- delivered message of chat-1 to the model that already carries a time of
-- reading.
begin;
insert into public.profile_action_logs
  (id, profile_id, target_user_id, actor_user_id, action_type, title, status,
   related_table, related_text, read_at)
values
  ('00000000-0000-4000-8000-0000000000b1', '00000000-0000-4000-8000-0000000000a1',
   '00000000-0000-4000-8000-000000000020', '00000000-0000-4000-8000-000000000021',
   'message', 'first', 'sent', 'selection_chat_messages', 'chat-1', null),
  ('00000000-0000-4000-8000-0000000000b2', '00000000-0000-4000-8000-0000000000a1',
   '00000000-0000-4000-8000-000000000020', '00000000-0000-4000-8000-000000000021',
   'message', 'second', 'delivered', 'selection_chat_messages', 'chat-1', null),
  ('00000000-0000-4000-8000-0000000000b3', '00000000-0000-4000-8000-0000000000a1',
   '00000000-0000-4000-8000-000000000021', '00000000-0000-4000-8000-000000000020',
   'message', 'reply', 'sent', 'selection_chat_messages', 'chat-1', null),
  ('00000000-0000-4000-8000-0000000000b4', '00000000-0000-4000-8000-0000000000a1',
   '00000000-0000-4000-8000-000000000020', '00000000-0000-4000-8000-000000000021',
   'message', 'other chat', 'sent', 'selection_chat_messages', 'chat-2', null),
  ('00000000-0000-4000-8000-0000000000b5', '00000000-0000-4000-8000-0000000000a1',
   '00000000-0000-4000-8000-000000000022', '00000000-0000-4000-8000-000000000021',
   'message', 'to the outsider', 'sent', 'selection_chat_messages', 'chat-1', null),
  ('00000000-0000-4000-8000-0000000000b6', '00000000-0000-4000-8000-0000000000a1',
   '00000000-0000-4000-8000-000000000020', '00000000-0000-4000-8000-000000000021',
   'invite', 'invitation', 'sent', 'castings', 'chat-1', null),
  ('00000000-0000-4000-8000-0000000000b7', '00000000-0000-4000-8000-0000000000a1',
   '00000000-0000-4000-8000-000000000020', '00000000-0000-4000-8000-000000000021',
   'message', 'read before', 'read', 'selection_chat_messages', 'chat-1',
   '2026-01-01 00:00:00+00'),
  ('00000000-0000-4000-8000-0000000000b8', '00000000-0000-4000-8000-0000000000a1',
   '00000000-0000-4000-8000-000000000020', '00000000-0000-4000-8000-000000000021',
   'message', 'failed', 'failed', 'selection_chat_messages', 'chat-1', null),
  ('00000000-0000-4000-8000-0000000000b9', '00000000-0000-4000-8000-0000000000a1',
   '00000000-0000-4000-8000-000000000020', '00000000-0000-4000-8000-000000000020',
   'message', 'to oneself', 'sent', 'selection_chat_messages', 'chat-1', null),
  ('00000000-0000-4000-8000-0000000000ba', '00000000-0000-4000-8000-0000000000a1',
   '00000000-0000-4000-8000-000000000020', '00000000-0000-4000-8000-000000000021',
   'message', 'timed', 'delivered', 'selection_chat_messages', 'chat-1',
   '2026-02-02 00:00:00+00');
insert into public.admin_action_logs(id, actor_user_id, action_type, title)
values ('00000000-0000-4000-8000-0000000000c1', '00000000-0000-4000-8000-000000000001',
        'profile_approved', 'approved');
commit;

-- 0. The rules and the calls as they stand after the files.
select public.case_expect(
  (select string_agg(polname::text || ':' || polcmd::text, ' | ' order by polname)
          = 'Admins can delete profile action logs:d | Admins can update profile action logs:w | '
            'Only admins can view profile action logs:r | Users can insert own profile action logs:a'
   from pg_policy where polrelid = 'public.profile_action_logs'::regclass),
  '0a the journal of profile actions has four rules: read, change and delete for admins, insert in one''s own name');
select public.case_expect(
  (select string_agg(polname::text || ':' || polcmd::text, ' | ' order by polname)
          = 'Admins can delete admin action logs:d | Admins can insert admin action logs:a | '
            'Admins can view admin action logs:r'
   from pg_policy where polrelid = 'public.admin_action_logs'::regclass),
  '0b the admin journal has three rules, all for admins, and none to change a row');
select public.case_expect(
  not has_function_privilege('anon', 'public.mark_chat_action_logs_read(text)', 'execute')
  and has_function_privilege('authenticated', 'public.mark_chat_action_logs_read(text)', 'execute'),
  '0c the read mark is callable by a signed-in account and not by a guest');

-- 1. A guest.
begin;
set local role anon;
select set_config('test.uid', '', true);
select public.case_expect(
  (select count(*) = 0 from public.profile_action_logs)
  and (select count(*) = 0 from public.admin_action_logs),
  '1a a guest reads neither journal');
select public.case_expect(
  public.case_refused(
    $q$insert into public.profile_action_logs(profile_id, action_type, title)
       values ('00000000-0000-4000-8000-0000000000a1', 'invite', 'guest')$q$,
    'row-level security'),
  '1b a guest cannot add a row');
select public.case_expect(
  public.case_changed($q$update public.profile_action_logs set title = 'guest'$q$) = 0
  and public.case_changed($q$delete from public.profile_action_logs$q$) = 0
  and public.case_changed($q$delete from public.admin_action_logs$q$) = 0,
  '1c a guest changes and deletes nothing');
select public.case_expect(
  public.case_refused($q$select public.mark_chat_action_logs_read('chat-1')$q$, 'permission denied'),
  '1d a guest cannot set a read mark');
-- Refused either at the call or by the admin check inside, depending on the
-- default privileges of the database; both messages name the audit logs.
select public.case_expect(
  public.case_refused($q$select public.clear_action_audit_logs()$q$, 'audit'),
  '1e a guest cannot clear the journals');
rollback;
select public.case_expect(
  (select count(*) = 10 from public.profile_action_logs)
  and (select count(*) = 1 from public.admin_action_logs),
  '1f both journals are intact after the guest');

-- 2. An ordinary account that is a side of the entries (the recipient).
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000020', true);
select public.case_expect(
  (select count(*) = 0 from public.profile_action_logs)
  and (select count(*) = 0 from public.admin_action_logs),
  '2a an ordinary account reads neither journal, its own entries included');
select public.case_expect(
  public.case_changed(
    $q$update public.profile_action_logs set status = 'read', read_at = now()
       where related_table = 'selection_chat_messages' and related_text = 'chat-1'
         and actor_user_id <> '00000000-0000-4000-8000-000000000020'$q$) = 0,
  '2b the direct update the app used to send matches no rows');
select public.case_expect(
  public.case_changed($q$update public.profile_action_logs set title = 'rewritten'$q$) = 0,
  '2c an update without a condition changes nothing either');
select public.case_expect(
  public.case_changed($q$delete from public.profile_action_logs$q$) = 0
  and public.case_changed($q$delete from public.admin_action_logs$q$) = 0,
  '2d an ordinary account deletes nothing');
select public.case_expect(
  public.case_refused(
    $q$insert into public.admin_action_logs(actor_user_id, action_type, title)
       values ('00000000-0000-4000-8000-000000000020', 'x', 'y')$q$,
    'row-level security'),
  '2e an ordinary account cannot write to the admin journal');
select public.case_expect(
  public.case_refused(
    $q$insert into public.profile_action_logs(profile_id, actor_user_id, action_type, title)
       values ('00000000-0000-4000-8000-0000000000a1',
               '00000000-0000-4000-8000-000000000001', 'invite', 'as admin')$q$,
    'row-level security'),
  '2f an entry cannot be written in another account''s name');
select public.case_expect(
  public.case_refused($q$select public.clear_action_audit_logs()$q$, 'Only admins'),
  '2g an ordinary account cannot clear the journals');
rollback;
select public.case_expect(
  (select count(*) = 10 and bool_and(title <> 'rewritten') from public.profile_action_logs),
  '2h the journal is intact after the ordinary account');

-- 3. The read mark.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000021', true);
select public.case_expect(
  public.mark_chat_action_logs_read('chat-1') = 1,
  '3a the client marks only the reply addressed to them, not their own messages');
select set_config('test.uid', '00000000-0000-4000-8000-000000000001', true);
select public.case_expect(
  public.mark_chat_action_logs_read('chat-1') = 0,
  '3a2 an admin who is not the recipient marks nothing');
select set_config('test.uid', '00000000-0000-4000-8000-000000000022', true);
select public.case_expect(
  public.mark_chat_action_logs_read('chat-1') = 1,
  '3b the outsider marks only the entry addressed to them');
select set_config('test.uid', '00000000-0000-4000-8000-000000000020', true);
select public.case_expect(
  public.mark_chat_action_logs_read('') = 0
  and public.mark_chat_action_logs_read(null) = 0
  and public.mark_chat_action_logs_read('no-such-chat') = 0,
  '3c an empty or unknown chat marks nothing');
select public.case_expect(
  public.mark_chat_action_logs_read(' chat-1 ') = 3,
  '3d the recipient marks the three waiting messages of the chat');
select public.case_expect(
  public.mark_chat_action_logs_read('chat-1') = 0,
  '3e a second call has nothing left to mark');
reset role;
select public.case_expect(
  (select string_agg(right(id::text, 2) || '=' || status, ' ' order by id)
          = 'b1=read b2=read b3=read b4=sent b5=read b6=sent b7=read b8=failed b9=sent ba=read'
   from public.profile_action_logs),
  '3f only the waiting messages of that chat addressed to the caller are marked');
select public.case_expect(
  (select bool_and(read_at is not null) from public.profile_action_logs
   where right(id::text, 2) in ('b1', 'b2', 'b3', 'b5'))
  and (select read_at = '2026-01-01 00:00:00+00' from public.profile_action_logs
       where right(id::text, 2) = 'b7')
  and (select read_at = '2026-02-02 00:00:00+00' from public.profile_action_logs
       where right(id::text, 2) = 'ba')
  and (select bool_and(read_at is null) from public.profile_action_logs
       where right(id::text, 2) in ('b4', 'b6', 'b8', 'b9')),
  '3g the time of reading is set once and an earlier one is kept');
select public.case_expect(
  (select bool_and(title in ('first', 'second', 'reply', 'to the outsider', 'timed')) from public.profile_action_logs
   where status = 'read' and right(id::text, 2) <> 'b7'),
  '3h the mark changes nothing but the status and its times');
rollback;

-- 4. An entry written in one's own name (the app writes the journal this way).
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000021', true);
insert into public.profile_action_logs(profile_id, target_user_id, actor_user_id, action_type, title)
values ('00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-000000000020',
        '00000000-0000-4000-8000-000000000021', 'message', 'own entry');
reset role;
select public.case_expect(
  (select count(*) = 1 from public.profile_action_logs where title = 'own entry'),
  '4a a signed-in account writes an entry in its own name');
rollback;

-- 5. An admin.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000001', true);
select public.case_expect(
  (select count(*) = 10 from public.profile_action_logs)
  and (select count(*) = 1 from public.admin_action_logs),
  '5a an admin reads both journals');
select public.case_expect(
  public.case_changed(
    $q$update public.profile_action_logs set status = 'archived'
       where id = '00000000-0000-4000-8000-0000000000b8'$q$) = 1,
  '5b an admin may change a row of the journal of profile actions');
select public.case_expect(
  public.case_changed($q$update public.admin_action_logs set title = 'edited'$q$) = 0,
  '5c nobody changes a row of the admin journal, an admin included');
select public.case_expect(
  public.case_changed(
    $q$delete from public.profile_action_logs
       where id in ('00000000-0000-4000-8000-0000000000b1',
                    '00000000-0000-4000-8000-0000000000ff')$q$) = 1,
  '5d deleting by a list removes the rows that exist and reports their number');
select public.case_expect(
  public.clear_action_audit_logs()
    = jsonb_build_object('profile_action_logs_deleted', 9, 'admin_action_logs_deleted', 1),
  '5e an admin clears both journals and gets the numbers');
select public.case_expect(
  (select count(*) = 0 from public.profile_action_logs)
  and (select count(*) = 0 from public.admin_action_logs),
  '5f nothing is left after the clearing');
rollback;

select public.case_expect(
  (select count(*) = 10 from public.profile_action_logs)
  and (select count(*) = 1 from public.admin_action_logs),
  '6 the scenarios left the rows as they were');

select 'action logs access cases passed' as result;

-- Disposable local PostgreSQL only. No customer data.
-- Run after selection_chat_list_states_fixture.sql and
-- sql/selection_chat_list_states.sql (twice).
--
-- Every action runs under the role a real caller has (anon / authenticated),
-- never as the database owner. A failed expectation raises and stops the run.
insert into auth.users(id) values
  ('00000000-0000-4000-8000-0000000000a1'),  -- model
  ('00000000-0000-4000-8000-0000000000b2'),  -- agent
  ('00000000-0000-4000-8000-0000000000c3');  -- outsider
insert into public.selection_chats(id, model_user_id, agent_user_id, updated_at) values
  ('00000000-0000-4000-8000-00000000e001', '00000000-0000-4000-8000-0000000000a1',
   '00000000-0000-4000-8000-0000000000b2', now() - interval '1 day'),
  ('00000000-0000-4000-8000-00000000e002', '00000000-0000-4000-8000-0000000000a1',
   '00000000-0000-4000-8000-0000000000b2', now() - interval '1 day');

create or replace function public.case_expect(p_ok boolean, p_name text)
returns void language plpgsql as $$
begin
  if p_ok is not true then
    raise exception 'CASE FAILED: %', p_name;
  end if;
end;
$$;

-- Runs p_sql and reports whether it was refused for the expected reason,
-- so a case cannot pass because of some unrelated error.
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

-- 0. What the script leaves installed.
select public.case_expect(
  (select count(*) from information_schema.columns
   where table_schema = 'public' and table_name = 'selection_chats'
     and column_name in ('model_pinned_at', 'agent_pinned_at',
                         'model_archived_at', 'agent_archived_at')) = 4,
  '0a the four state columns exist');
select public.case_expect(
  has_function_privilege('authenticated',
    'public.set_selection_chat_pinned(uuid, boolean)', 'execute')
  and has_function_privilege('authenticated',
    'public.set_selection_chat_archived(uuid, boolean)', 'execute'),
  '0b a signed-in account may call both functions');
select public.case_expect(
  not has_function_privilege('anon',
    'public.set_selection_chat_pinned(uuid, boolean)', 'execute')
  and not has_function_privilege('anon',
    'public.set_selection_chat_archived(uuid, boolean)', 'execute'),
  '0c a guest has no right to call either function');

-- 1. The model pins the chat: only the model's own mark changes.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select public.set_selection_chat_pinned('00000000-0000-4000-8000-00000000e001', true);
commit;
select public.case_expect(
  (select model_pinned_at is not null and agent_pinned_at is null
          and model_archived_at is null and agent_archived_at is null
   from public.selection_chats where id = '00000000-0000-4000-8000-00000000e001'),
  '1a pinning sets only the caller''s own pin');
select public.case_expect(
  (select model_pinned_at is null from public.selection_chats
   where id = '00000000-0000-4000-8000-00000000e002'),
  '1b another chat of the same account is untouched');

-- 2. The agent archives the same chat: the model's pin stays.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000b2', true);
select public.set_selection_chat_archived('00000000-0000-4000-8000-00000000e001', true);
commit;
select public.case_expect(
  (select agent_archived_at is not null and model_archived_at is null
          and model_pinned_at is not null and agent_pinned_at is null
   from public.selection_chats where id = '00000000-0000-4000-8000-00000000e001'),
  '2a archiving sets only the caller''s own mark and keeps the other side''s pin');

-- 3. Unpinning and restoring clear only the caller's own mark.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select public.set_selection_chat_pinned('00000000-0000-4000-8000-00000000e001', false);
commit;
select public.case_expect(
  (select model_pinned_at is null and agent_archived_at is not null
   from public.selection_chats where id = '00000000-0000-4000-8000-00000000e001'),
  '3a unpinning clears the pin and keeps the other side''s archive mark');
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000b2', true);
select public.set_selection_chat_archived('00000000-0000-4000-8000-00000000e001', false);
select public.set_selection_chat_pinned('00000000-0000-4000-8000-00000000e001', null);
commit;
select public.case_expect(
  (select agent_archived_at is null and agent_pinned_at is null
   from public.selection_chats where id = '00000000-0000-4000-8000-00000000e001'),
  '3b restoring clears the archive mark; an empty flag means not pinned');

-- 4. An outsider and a guest change nothing.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000c3', true);
select public.set_selection_chat_pinned('00000000-0000-4000-8000-00000000e002', true);
select public.set_selection_chat_archived('00000000-0000-4000-8000-00000000e002', true);
commit;
begin;
set local role anon;
select set_config('test.uid', '', true);
select public.case_expect(
  public.case_refused($q$
    select public.set_selection_chat_pinned(
      '00000000-0000-4000-8000-00000000e002', true)$q$, 'permission denied'),
  '4a a guest cannot call pin');
select public.case_expect(
  public.case_refused($q$
    select public.set_selection_chat_archived(
      '00000000-0000-4000-8000-00000000e002', true)$q$, 'permission denied'),
  '4b a guest cannot call archive');
commit;
select public.case_expect(
  (select model_pinned_at is null and agent_pinned_at is null
          and model_archived_at is null and agent_archived_at is null
          and updated_at < now() - interval '12 hours'
   from public.selection_chats where id = '00000000-0000-4000-8000-00000000e002'),
  '4c an outsider''s calls leave the chat untouched');

-- 5. The other way round: the agent pins, the model archives.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000b2', true);
select public.set_selection_chat_pinned('00000000-0000-4000-8000-00000000e002', true);
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select public.set_selection_chat_archived('00000000-0000-4000-8000-00000000e002', true);
commit;
select public.case_expect(
  (select agent_pinned_at is not null and model_pinned_at is null
          and model_archived_at is not null and agent_archived_at is null
   from public.selection_chats where id = '00000000-0000-4000-8000-00000000e002'),
  '5a each side keeps its own pin and its own archive mark');

select 'selection chat list state cases passed' as result;

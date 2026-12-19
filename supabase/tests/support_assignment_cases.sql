-- Disposable local PostgreSQL only. No customer data.
-- Run after support_assignment_fixture.sql and, in this order,
-- sql/support_center_mvp.sql, sql/support_admin_inbox.sql,
-- sql/support_user_replies.sql, sql/support_unread_messages.sql,
-- sql/support_access_and_delete.sql, sql/support_ticket_assignment.sql (twice).
--
-- Every action runs under the role a real caller has (anon / authenticated),
-- never as the database owner. A failed expectation raises and stops the run.
insert into auth.users(id) values
  ('00000000-0000-4000-8000-0000000000a1'),  -- user, owner of the tickets
  ('00000000-0000-4000-8000-0000000000b2'),  -- another user
  ('00000000-0000-4000-8000-0000000000c3'),  -- staff: admin
  ('00000000-0000-4000-8000-0000000000d4');  -- staff: support
insert into public.user_roles(user_id, role) values
  ('00000000-0000-4000-8000-0000000000c3', 'admin'),
  ('00000000-0000-4000-8000-0000000000d4', 'support');

create table public.case_state(key text primary key, value text);
grant all on public.case_state to anon, authenticated;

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

create or replace function public.case_ticket(p_key text)
returns uuid language sql stable as $$
  select value::uuid from public.case_state where key = p_key
$$;

-- Unread counter the current caller gets for one ticket (0 when no row).
create or replace function public.case_unread(p_key text)
returns bigint language sql stable as $$
  select coalesce((
    select u.unread_count from public.support_unread_counts() u
    where u.ticket_id = public.case_ticket(p_key)), 0)
$$;

-- 0. What the scripts leave installed.
select public.case_expect(
  to_regprocedure('public.claim_support_ticket(uuid)') is not null,
  '0a claim function exists');
select public.case_expect(
  not has_function_privilege('anon', 'public.claim_support_ticket(uuid)', 'execute'),
  '0b guest has no right to call claim');
select public.case_expect(
  has_function_privilege('authenticated', 'public.claim_support_ticket(uuid)', 'execute'),
  '0c signed-in account may call claim');
select public.case_expect(
  not has_function_privilege('anon', 'public.support_unread_counts()', 'execute'),
  '0d guest has no right to call unread counts');
select public.case_expect(
  (select count(*) from pg_policies
   where schemaname = 'public' and tablename = 'support_messages'
     and policyname = 'Support staff can add messages') = 0,
  '0e reply rule for any staff member is gone');
select public.case_expect(
  (select count(*) from pg_policies
   where schemaname = 'public' and tablename = 'support_messages'
     and policyname = 'Assigned support staff can add messages'
     and cmd = 'INSERT') = 1,
  '0f reply rule for the assigned staff member is present once');

-- 1. A user opens a ticket. It waits in the shared queue and every staff
--    member is told about it.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
insert into public.case_state(key, value)
select 't1', public.create_support_ticket(
  'account', 'Fixture subject one', 'Fixture first message')::text;
commit;
select public.case_expect(
  (select status = 'queued_for_admin' and assigned_to is null
   from public.support_tickets where id = public.case_ticket('t1')),
  '1a new ticket waits in the queue without an assignee');
select public.case_expect(
  (select count(*) from public.fixture_notifications
   where kind = 'support_ticket_created'
     and data->>'ticket_id' = public.case_ticket('t1')::text
     and user_id in ('00000000-0000-4000-8000-0000000000c3',
                     '00000000-0000-4000-8000-0000000000d4')) = 2
  and (select count(*) from public.fixture_notifications) = 2,
  '1b every staff member, and nobody else, is notified about a new ticket');

-- 2. Until someone takes it, every staff member sees it as unread.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000c3', true);
select public.case_expect(public.case_unread('t1') = 1, '2a admin sees the queued ticket as unread');
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000d4', true);
select public.case_expect(public.case_unread('t1') = 1, '2b support sees the queued ticket as unread');
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000b2', true);
select public.case_expect(public.case_unread('t1') = 0, '2c another user sees nothing');
select public.case_expect(
  (select count(*) from public.support_tickets) = 0,
  '2d another user cannot read the ticket');
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select public.case_expect(public.case_unread('t1') = 0, '2e the owner has nothing unread yet');
commit;

-- 3. Only staff may take a ticket.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000b2', true);
select public.case_expect(
  public.case_refused(
    $q$select public.claim_support_ticket(public.case_ticket('t1'))$q$,
    'Access denied'),
  '3a an ordinary user cannot take a ticket');
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select public.case_expect(
  public.case_refused(
    $q$select public.claim_support_ticket(public.case_ticket('t1'))$q$,
    'Access denied'),
  '3b the owner cannot take the own ticket');
commit;
begin;
set local role anon;
select set_config('test.uid', '', true);
select public.case_expect(
  public.case_refused(
    $q$select public.claim_support_ticket(public.case_ticket('t1'))$q$,
    'permission denied'),
  '3c a guest cannot call claim');
select public.case_expect(
  public.case_refused(
    $q$select * from public.support_unread_counts()$q$,
    'permission denied'),
  '3d a guest cannot call unread counts');
commit;
select public.case_expect(
  (select assigned_to is null from public.support_tickets
   where id = public.case_ticket('t1')),
  '3e refused attempts leave the ticket unassigned');

-- 4. The first staff member gets the ticket, the second is told it is taken.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000c3', true);
select public.case_expect(
  public.claim_support_ticket(public.case_ticket('t1')) is true,
  '4a the first staff member takes the ticket');
commit;
select public.case_expect(
  (select assigned_to = '00000000-0000-4000-8000-0000000000c3'
          and status = 'in_progress'
   from public.support_tickets where id = public.case_ticket('t1')),
  '4b the ticket is assigned and in progress');
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000d4', true);
select public.case_expect(
  public.claim_support_ticket(public.case_ticket('t1')) is false,
  '4c the second staff member is told the ticket is taken');
commit;
select public.case_expect(
  (select assigned_to = '00000000-0000-4000-8000-0000000000c3'
   from public.support_tickets where id = public.case_ticket('t1')),
  '4d the assignee did not change');
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000c3', true);
select public.case_expect(
  public.claim_support_ticket(public.case_ticket('t1')) is true,
  '4e taking the own ticket again is harmless');
select public.case_expect(public.case_unread('t1') = 1, '4f the assignee keeps the unread counter');
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000d4', true);
select public.case_expect(public.case_unread('t1') = 0, '4g other staff no longer see it as unread');
select public.case_expect(
  (select count(*) from public.support_messages
   where ticket_id = public.case_ticket('t1')) = 1,
  '4h other staff can still read the conversation');
commit;
select public.case_expect(
  (select count(*) from public.fixture_notifications) = 2,
  '4i taking a ticket notifies nobody');

-- 5. Only the assignee can answer the user.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000d4', true);
select public.case_expect(
  public.case_refused($q$
    insert into public.support_messages(ticket_id, author_id, author_kind, body, source)
    values (public.case_ticket('t1'), '00000000-0000-4000-8000-0000000000d4',
            'admin', 'Fixture reply from the wrong person', 'admin')$q$,
    'row-level security'),
  '5a staff without the assignment cannot answer');
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000c3', true);
select public.case_expect(
  public.case_refused($q$
    insert into public.support_messages(ticket_id, author_id, author_kind, body, source)
    values (public.case_ticket('t1'), '00000000-0000-4000-8000-0000000000d4',
            'admin', 'Fixture reply under another name', 'admin')$q$,
    'row-level security'),
  '5b the assignee cannot answer under another account');
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select public.case_expect(
  public.case_refused($q$
    insert into public.support_messages(ticket_id, author_id, author_kind, body, source)
    values (public.case_ticket('t1'), '00000000-0000-4000-8000-0000000000a1',
            'admin', 'Fixture reply pretending to be staff', 'admin')$q$,
    'row-level security'),
  '5c a user cannot write as staff');
commit;
-- The same insert the admin screen sends.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000c3', true);
insert into public.support_messages(ticket_id, author_id, author_kind, body, source)
values (public.case_ticket('t1'), '00000000-0000-4000-8000-0000000000c3',
        'admin', 'Fixture reply', 'admin');
commit;
select public.case_expect(
  (select status = 'waiting_for_user' and first_response_at is not null
   from public.support_tickets where id = public.case_ticket('t1')),
  '5d the answer moves the ticket to waiting for the user');
select public.case_expect(
  (select count(*) from public.fixture_notifications
   where kind = 'support_reply'
     and user_id = '00000000-0000-4000-8000-0000000000a1') = 1
  and (select count(*) from public.fixture_notifications) = 3,
  '5e only the owner is notified about the answer');

-- 6. A follow-up from the user returns the ticket to the queue and notifies
--    the assignee only.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select public.case_expect(public.case_unread('t1') = 1, '6a the owner sees the answer as unread');
insert into public.support_messages(ticket_id, author_id, author_kind, body, source)
values (public.case_ticket('t1'), '00000000-0000-4000-8000-0000000000a1',
        'user', 'Fixture follow-up', 'in_app');
commit;
select public.case_expect(
  (select status = 'queued_for_admin'
          and assigned_to = '00000000-0000-4000-8000-0000000000c3'
   from public.support_tickets where id = public.case_ticket('t1')),
  '6b the follow-up queues the ticket and keeps the assignee');
select public.case_expect(
  (select count(*) from public.fixture_notifications
   where kind = 'support_user_reply'
     and user_id = '00000000-0000-4000-8000-0000000000c3') = 1,
  '6c the assignee is notified about the follow-up');
select public.case_expect(
  (select count(*) from public.fixture_notifications
   where kind = 'support_user_reply') = 1,
  '6d other staff are not notified about a follow-up in a taken ticket');

-- 7. Unread counters and marking as read stay per person.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000c3', true);
select public.case_expect(public.case_unread('t1') = 2, '7a the assignee has two unread user messages');
select public.mark_support_ticket_read(public.case_ticket('t1'));
select public.case_expect(public.case_unread('t1') = 0, '7b reading clears the assignee counter');
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select public.case_expect(public.case_unread('t1') = 1, '7c the owner counter is not cleared by staff');
select public.mark_support_ticket_read(public.case_ticket('t1'));
select public.case_expect(public.case_unread('t1') = 0, '7d reading clears the owner counter');
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000b2', true);
select public.case_expect(
  public.case_refused(
    $q$select public.mark_support_ticket_read(public.case_ticket('t1'))$q$,
    'Access denied'),
  '7e another user cannot mark the ticket as read');
commit;

-- 8. An internal note of the assignee stays inside the team.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000c3', true);
insert into public.support_messages(
  ticket_id, author_id, author_kind, body, source, is_internal)
values (public.case_ticket('t1'), '00000000-0000-4000-8000-0000000000c3',
        'admin', 'Fixture internal note', 'admin', true);
commit;
select public.case_expect(
  (select count(*) from public.fixture_notifications
   where user_id = '00000000-0000-4000-8000-0000000000a1') = 1,
  '8a an internal note does not notify the user');
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select public.case_expect(
  (select count(*) from public.support_messages
   where ticket_id = public.case_ticket('t1') and is_internal) = 0,
  '8b the user cannot read an internal note');
commit;

-- 9. A second ticket nobody took: the follow-up is announced to every staff
--    member and every staff member keeps seeing it.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
insert into public.case_state(key, value)
select 't2', public.create_support_ticket(
  'other', 'Fixture subject two', 'Fixture first message')::text;
insert into public.support_messages(ticket_id, author_id, author_kind, body, source)
values (public.case_ticket('t2'), '00000000-0000-4000-8000-0000000000a1',
        'user', 'Fixture follow-up', 'in_app');
commit;
select public.case_expect(
  (select status = 'queued_for_admin' and assigned_to is null
   from public.support_tickets where id = public.case_ticket('t2')),
  '9a the second ticket waits in the queue');
select public.case_expect(
  (select count(*) from public.fixture_notifications
   where kind = 'support_user_reply'
     and data->>'ticket_id' = public.case_ticket('t2')::text
     and user_id in ('00000000-0000-4000-8000-0000000000c3',
                     '00000000-0000-4000-8000-0000000000d4')) = 2
  and (select count(*) from public.fixture_notifications
       where data->>'ticket_id' = public.case_ticket('t2')::text
         and user_id = '00000000-0000-4000-8000-0000000000a1') = 0,
  '9b a follow-up in a ticket nobody took is announced to every staff member');
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000c3', true);
select public.case_expect(public.case_unread('t2') = 2, '9c admin sees both messages as unread');
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000d4', true);
select public.case_expect(public.case_unread('t2') = 2, '9d support sees both messages as unread');
select public.case_expect(
  public.claim_support_ticket(public.case_ticket('t2')) is true,
  '9e support takes the second ticket');
insert into public.support_messages(ticket_id, author_id, author_kind, body, source)
values (public.case_ticket('t2'), '00000000-0000-4000-8000-0000000000d4',
        'admin', 'Fixture reply', 'admin');
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000c3', true);
select public.case_expect(
  public.case_refused($q$
    insert into public.support_messages(ticket_id, author_id, author_kind, body, source)
    values (public.case_ticket('t2'), '00000000-0000-4000-8000-0000000000c3',
            'admin', 'Fixture reply from the wrong person', 'admin')$q$,
    'row-level security'),
  '9f the admin cannot answer in a ticket taken by support');
select public.case_expect(
  public.claim_support_ticket(public.case_ticket('t2')) is false,
  '9g the admin cannot take over a ticket through claim');
commit;
-- Once support has the ticket, the next follow-up reaches support only.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
insert into public.support_messages(ticket_id, author_id, author_kind, body, source)
values (public.case_ticket('t2'), '00000000-0000-4000-8000-0000000000a1',
        'user', 'Fixture second follow-up', 'in_app');
commit;
select public.case_expect(
  (select count(*) from public.fixture_notifications
   where kind = 'support_user_reply'
     and data->>'ticket_id' = public.case_ticket('t2')::text
     and user_id = '00000000-0000-4000-8000-0000000000d4') = 2
  and (select count(*) from public.fixture_notifications
       where kind = 'support_user_reply'
         and data->>'ticket_id' = public.case_ticket('t2')::text
         and user_id = '00000000-0000-4000-8000-0000000000c3') = 1,
  '9h after the ticket is taken only the assignee hears about a follow-up');

-- 10. Taking a ticket changes only a queued status.
insert into public.support_tickets(id, user_id, category, subject, status)
values ('00000000-0000-4000-8000-00000000e003',
        '00000000-0000-4000-8000-0000000000b2', 'other',
        'Fixture subject three', 'waiting_for_user');
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000d4', true);
select public.case_expect(
  public.claim_support_ticket('00000000-0000-4000-8000-00000000e003') is true,
  '10a a ticket in another status can be taken');
select public.case_expect(
  public.claim_support_ticket('00000000-0000-4000-8000-00000000e0ff') is false,
  '10b an unknown ticket is reported as not taken');
commit;
select public.case_expect(
  (select status = 'waiting_for_user'
          and assigned_to = '00000000-0000-4000-8000-0000000000d4'
   from public.support_tickets
   where id = '00000000-0000-4000-8000-00000000e003'),
  '10c the status of a ticket that was not queued is kept');

-- 11. A new ticket is announced to staff but never to its own author.
insert into public.support_tickets(id, user_id, category, subject, status)
values ('00000000-0000-4000-8000-00000000e004',
        '00000000-0000-4000-8000-0000000000d4', 'other',
        'Fixture subject four', 'queued_for_admin');
select public.case_expect(
  (select count(*) from public.fixture_notifications
   where kind = 'support_ticket_created'
     and data->>'ticket_id' = '00000000-0000-4000-8000-00000000e004'
     and user_id = '00000000-0000-4000-8000-0000000000c3') = 1
  and (select count(*) from public.fixture_notifications
       where data->>'ticket_id' = '00000000-0000-4000-8000-00000000e004') = 1,
  '11a a staff member who opens a ticket is not notified about it');
-- The same for a follow-up of a staff member in the own unassigned ticket.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000d4', true);
insert into public.support_messages(ticket_id, author_id, author_kind, body, source)
values ('00000000-0000-4000-8000-00000000e004',
        '00000000-0000-4000-8000-0000000000d4', 'user', 'Fixture first message', 'in_app');
insert into public.support_messages(ticket_id, author_id, author_kind, body, source)
values ('00000000-0000-4000-8000-00000000e004',
        '00000000-0000-4000-8000-0000000000d4', 'user', 'Fixture follow-up', 'in_app');
commit;
select public.case_expect(
  (select count(*) from public.fixture_notifications
   where kind = 'support_user_reply'
     and data->>'ticket_id' = '00000000-0000-4000-8000-00000000e004'
     and user_id = '00000000-0000-4000-8000-0000000000c3') = 1
  and (select count(*) from public.fixture_notifications
       where data->>'ticket_id' = '00000000-0000-4000-8000-00000000e004'
         and user_id = '00000000-0000-4000-8000-0000000000d4') = 0,
  '11b the author of a follow-up is not notified about it');

select 'support assignment cases passed' as result;

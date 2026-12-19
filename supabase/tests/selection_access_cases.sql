-- Disposable local PostgreSQL only. No customer data.
-- Run after selection_access_fixture.sql and, in this order,
-- sql/selection_rls_hard_reset.sql, sql/public_selection_client_feedback.sql,
-- sql/external_access_security_hardening.sql.
--
-- Every check runs under the role a real caller has (anon / authenticated),
-- never as the database owner. A failed expectation raises and stops the run.
insert into auth.users(id) values
  ('00000000-0000-4000-8000-0000000000a1'),  -- agent, owner of the selection
  ('00000000-0000-4000-8000-0000000000b2'),  -- another signed-in account
  ('00000000-0000-4000-8000-0000000000c3');  -- model who is in the selection
insert into public.user_profiles(user_id, full_name, company_name, email, phone)
values (
  '00000000-0000-4000-8000-0000000000a1',
  'Fixture Agent', 'Fixture Agency', 'agent@example.invalid', '+00000000000'
);
insert into public.profiles(id, user_id, full_name) values
  ('00000000-0000-4000-8000-00000000f001',
   '00000000-0000-4000-8000-0000000000c3', 'Fixture Model One'),
  ('00000000-0000-4000-8000-00000000f002', null, 'Fixture Model Two'),
  ('00000000-0000-4000-8000-00000000f003', null, 'Fixture Model Outside');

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

-- 1. The agent creates a selection with project details and two profiles.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select set_config('test.agent', 'yes', true);
insert into public.selections(
  id, title, created_by, client_name, brand_name, budget, location,
  project_dates, project_roles
) values (
  '00000000-0000-4000-8000-00000000e001', 'Fixture selection',
  '00000000-0000-4000-8000-0000000000a1', 'Fixture Client', 'Fixture Brand',
  'FIXTURE-BUDGET', 'Fixture City', 'Fixture dates', 'Fixture roles'
);
insert into public.selection_items(selection_id, profile_id) values
  ('00000000-0000-4000-8000-00000000e001',
   '00000000-0000-4000-8000-00000000f001'),
  ('00000000-0000-4000-8000-00000000e001',
   '00000000-0000-4000-8000-00000000f002');
commit;

-- 2. Another account without the agent role cannot create a selection.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000b2', true);
select public.case_expect(
  public.case_refused($q$
    insert into public.selections(title, created_by)
    values ('Not allowed', '00000000-0000-4000-8000-0000000000b2')
  $q$, 'row-level security'),
  'an account without the agent role cannot create a selection'
);
commit;

-- 3. While the selection is not published a guest sees neither the row nor
--    the items, and a signed-in outsider does not either.
begin;
set local role anon;
select public.case_expect(
  (select count(*) from public.selections) = 0,
  'guest does not see an unpublished selection'
);
select public.case_expect(
  (select count(*) from public.selection_items) = 0,
  'guest does not see items of an unpublished selection'
);
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000b2', true);
select public.case_expect(
  (select count(*) from public.selections) = 0,
  'outsider does not see an unpublished selection'
);
commit;
-- The model who is in the selection does see the row, project details
-- included: the policy is per row, not per column.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000c3', true);
select public.case_expect(
  (select budget from public.selections
    where id = '00000000-0000-4000-8000-00000000e001') = 'FIXTURE-BUDGET',
  'OBSERVED (SEL-02): a model in the selection can read client and budget'
);
commit;

-- 4. A stranger cannot publish somebody else's selection or issue a link.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000b2', true);
select public.case_expect(
  public.case_refused($q$
    select public.set_selection_public(
      '00000000-0000-4000-8000-00000000e001', true)
  $q$, 'Selection not found or access denied'),
  'outsider cannot publish the selection'
);
select public.case_expect(
  public.case_refused($q$
    select public.create_selection_feedback_access_token(
      '00000000-0000-4000-8000-00000000e001')
  $q$, 'Selection not found or access denied'),
  'outsider cannot issue a voting link'
);
commit;

-- 5. The owner publishes and issues a voting link.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select public.set_selection_public(
  '00000000-0000-4000-8000-00000000e001', true);
insert into public.case_state(key, value)
select 'token', public.create_selection_feedback_access_token(
  '00000000-0000-4000-8000-00000000e001');
select public.case_expect(
  (select status from public.selections
    where id = '00000000-0000-4000-8000-00000000e001') = 'sent_to_client',
  'publishing a draft marks it as sent to the client'
);
commit;

-- 6. What the holder of the link can read. These two are observations of
--    the current rules, recorded for the SEL-02 decision, not a target.
begin;
set local role anon;
select public.case_expect(
  (select client_name || '/' || budget from public.selections
    where id = '00000000-0000-4000-8000-00000000e001')
    = 'Fixture Client/FIXTURE-BUDGET',
  'OBSERVED (SEL-02): a guest with the link can read client and budget'
);
select public.case_expect(
  (select count(*) from public.selection_items
    where selection_id = '00000000-0000-4000-8000-00000000e001') = 2,
  'guest sees the items of a published selection'
);
select public.case_expect(
  (select count(*) from public.user_profiles) = 0,
  'guest cannot read the manager account row (email, phone)'
);
select public.case_expect(
  (select count(*) from public.selection_feedback_access_tokens) = 0,
  'guest cannot list voting links'
);
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000b2', true);
select public.case_expect(
  (select count(*) from public.user_profiles
    where user_id = '00000000-0000-4000-8000-0000000000a1') = 0,
  'another account cannot read the manager account row (email, phone)'
);
commit;

-- 7. Voting: only with a valid link, only for a profile in the selection.
begin;
set local role anon;
select public.case_expect(
  public.case_refused($q$
    select public.save_selection_client_feedback(
      '00000000-0000-4000-8000-00000000e001',
      '00000000-0000-4000-8000-00000000f001',
      'fixture-client-key-0001', 'not-the-token', 'reserve', 'no access')
  $q$, 'Invalid or expired selection access token'),
  'a vote without a valid link is refused'
);
select public.case_expect(
  public.case_refused($q$
    insert into public.selection_client_feedback(
      selection_id, profile_id, client_key, vote)
    values ('00000000-0000-4000-8000-00000000e001',
            '00000000-0000-4000-8000-00000000f001',
            'fixture-client-key-0001', 'selected')
  $q$, 'row-level security'),
  'a guest cannot write feedback rows directly'
);
select public.save_selection_client_feedback(
  '00000000-0000-4000-8000-00000000e001',
  '00000000-0000-4000-8000-00000000f001',
  'fixture-client-key-0001',
  (select value from public.case_state where key = 'token'),
  'reserve', '  Second date works.  ');
-- Repeating the same answer does not create a second row.
select public.save_selection_client_feedback(
  '00000000-0000-4000-8000-00000000e001',
  '00000000-0000-4000-8000-00000000f001',
  'fixture-client-key-0001',
  (select value from public.case_state where key = 'token'),
  'reserve', 'Second date works.');
select public.case_expect(
  public.case_refused($q$
    select public.save_selection_client_feedback(
      '00000000-0000-4000-8000-00000000e001',
      '00000000-0000-4000-8000-00000000f003',
      'fixture-client-key-0001',
      (select value from public.case_state where key = 'token'),
      'selected', '')
  $q$, 'Profile is not in this selection'),
  'a vote for a profile outside the selection is refused'
);
select public.case_expect(
  public.case_refused($q$
    select public.save_selection_client_feedback(
      '00000000-0000-4000-8000-00000000e001',
      '00000000-0000-4000-8000-00000000f001',
      'short',
      (select value from public.case_state where key = 'token'),
      'selected', '')
  $q$, 'Client key is required'),
  'a vote without a browser key is refused'
);
select public.case_expect(
  (select count(*) from public.get_selection_client_feedback(
      '00000000-0000-4000-8000-00000000e001', 'fixture-client-key-0001',
      (select value from public.case_state where key = 'token'))) = 1,
  'the client reads back exactly one own answer'
);
select public.case_expect(
  (select vote || '|' || comment from public.get_selection_client_feedback(
      '00000000-0000-4000-8000-00000000e001', 'fixture-client-key-0001',
      (select value from public.case_state where key = 'token')))
    = 'reserve|Second date works.',
  'the answer keeps the vote and the trimmed comment'
);
select public.case_expect(
  (select count(*) from public.get_selection_client_feedback(
      '00000000-0000-4000-8000-00000000e001', 'fixture-client-key-0001',
      'not-the-token')) = 0,
  'answers are not readable without a valid link'
);
select public.case_expect(
  (select count(*) from public.get_selection_client_feedback(
      '00000000-0000-4000-8000-00000000e001', 'fixture-client-key-0002',
      (select value from public.case_state where key = 'token'))) = 0,
  'another browser does not get this browser''s answers'
);
select public.case_expect(
  (select count(*) from public.selection_client_feedback) = 0,
  'a guest cannot read the feedback table directly'
);
commit;

-- 8. Who reads the answers in the cabinet.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select public.case_expect(
  (select count(*) from public.selection_client_feedback) = 1,
  'the owner reads the client answer'
);
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000b2', true);
select public.case_expect(
  (select count(*) from public.selection_client_feedback) = 0,
  'another account does not read the client answer'
);
select set_config('test.admin', 'yes', true);
select public.case_expect(
  (select count(*) from public.selection_client_feedback) = 1,
  'an admin reads the client answer'
);
commit;

-- 9. Withdrawing the link: the guest loses the selection and the old link
--    stops working for good, also after the selection is published again.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select public.set_selection_public(
  '00000000-0000-4000-8000-00000000e001', false);
commit;
begin;
set local role anon;
select public.case_expect(
  (select count(*) from public.selections) = 0,
  'after withdrawal the guest no longer sees the selection'
);
select public.case_expect(
  (select count(*) from public.selection_items) = 0,
  'after withdrawal the guest no longer sees the items'
);
select public.case_expect(
  public.case_refused($q$
    select public.save_selection_client_feedback(
      '00000000-0000-4000-8000-00000000e001',
      '00000000-0000-4000-8000-00000000f001',
      'fixture-client-key-0001',
      (select value from public.case_state where key = 'token'),
      'selected', '')
  $q$, 'Invalid or expired selection access token'),
  'after withdrawal the old link cannot vote'
);
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select public.set_selection_public(
  '00000000-0000-4000-8000-00000000e001', true);
insert into public.case_state(key, value)
select 'token2', public.create_selection_feedback_access_token(
  '00000000-0000-4000-8000-00000000e001');
commit;
begin;
set local role anon;
select public.case_expect(
  public.case_refused($q$
    select public.save_selection_client_feedback(
      '00000000-0000-4000-8000-00000000e001',
      '00000000-0000-4000-8000-00000000f001',
      'fixture-client-key-0001',
      (select value from public.case_state where key = 'token'),
      'selected', '')
  $q$, 'Invalid or expired selection access token'),
  'a withdrawn link stays invalid after the selection is published again'
);
select public.save_selection_client_feedback(
  '00000000-0000-4000-8000-00000000e001',
  '00000000-0000-4000-8000-00000000f001',
  'fixture-client-key-0001',
  (select value from public.case_state where key = 'token2'),
  'selected', '');
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select public.case_expect(
  (select count(*) from public.selection_client_feedback) = 1,
  'a changed answer replaces the previous one, no duplicate row'
);
select public.case_expect(
  (select status from public.selections
    where id = '00000000-0000-4000-8000-00000000e001') = 'selected',
  'a positive answer marks the selection as selected'
);
commit;

select 'selection access cases passed' as result;

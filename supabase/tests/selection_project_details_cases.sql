-- Disposable local PostgreSQL only. No customer data.
-- Run after, in this order: tests/selection_access_fixture.sql,
-- sql/selection_rls_hard_reset.sql, sql/public_selection_client_feedback.sql,
-- sql/external_access_security_hardening.sql, sql/subscriptions_and_limits.sql,
-- tests/selection_project_details_fixture.sql,
-- sql/selection_project_details.sql (twice: it must be safe to repeat).
--
-- Every check runs under the role a real caller has. A failed expectation
-- raises and stops the run.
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

-- 0. A selection that existed before the change: its client and budget were
--    moved, the open details stayed, nothing was lost.
begin;
select public.case_expect(
  (select client_name is null and budget is null
      and brand_name = 'Stored Brand' and is_public
   from public.selections
   where id = '00000000-0000-4000-8000-00000000e000'),
  'an existing published selection no longer holds client and budget'
);
select public.case_expect(
  (select client_name || '|' || budget from public.selection_private_details
   where selection_id = '00000000-0000-4000-8000-00000000e000')
    = 'Stored Client|STORED-BUDGET',
  'the existing values were moved, not dropped'
);
commit;
begin;
set local role anon;
select public.case_expect(
  (select count(*) from public.selections
   where id = '00000000-0000-4000-8000-00000000e000'
     and client_name is null and budget is null) = 1,
  'a guest with an old link no longer reads client and budget'
);
commit;
delete from public.selections
where id = '00000000-0000-4000-8000-00000000e000';
select public.case_expect(
  (select count(*) from public.selection_private_details) = 0,
  'deleting a selection removes its private details'
);

-- 1. The new way: everything in one call.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select set_config('test.agent', 'yes', true);
insert into public.case_state(key, value)
select 'first', public.create_selection_project(
  '  Fixture project  ',
  array['00000000-0000-4000-8000-00000000f001',
        '00000000-0000-4000-8000-00000000f002',
        '00000000-0000-4000-8000-00000000f001']::uuid[],
  true, '  30 seconds  ',
  ' Fixture Brand ', 'Fixture City', 'Fixture dates', 'Fixture roles',
  ' Fixture Client ', 'FIXTURE-BUDGET',
  '00000000-0000-4000-8000-00000000aa01'
)::text;
select public.case_expect(
  (select title || '|' || brand_name || '|' || location || '|' ||
          project_dates || '|' || project_roles || '|' ||
          request_video_intro::text || '|' || video_intro_requirements
   from public.selections
   where id = (select value::uuid from public.case_state where key = 'first'))
    = 'Fixture project|Fixture Brand|Fixture City|Fixture dates|Fixture roles|true|30 seconds',
  'the open project details are saved with the selection'
);
select public.case_expect(
  (select client_name is null and budget is null from public.selections
   where id = (select value::uuid from public.case_state where key = 'first')),
  'client and budget are not kept in the shared row'
);
select public.case_expect(
  (select client_name || '|' || budget from public.selection_private_details
   where selection_id =
     (select value::uuid from public.case_state where key = 'first'))
    = 'Fixture Client|FIXTURE-BUDGET',
  'the owner reads client and budget from the private details'
);
select public.case_expect(
  (select count(*) from public.selection_items
   where selection_id =
     (select value::uuid from public.case_state where key = 'first')) = 2,
  'a repeated profile id gives one item, two profiles give two items'
);
commit;

-- 2. A repeated request returns the same selection and creates nothing.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select set_config('test.agent', 'yes', true);
select public.case_expect(
  public.create_selection_project(
    'Fixture project', array['00000000-0000-4000-8000-00000000f001']::uuid[],
    false, '', '', '', '', '', '', '',
    '00000000-0000-4000-8000-00000000aa01'
  )::text = (select value from public.case_state where key = 'first'),
  'the same request id returns the selection created the first time'
);
select public.case_expect(
  (select count(*) from public.selections) = 1,
  'a repeated request does not create a second selection'
);
select public.case_expect(
  (select brand_name from public.selections) = 'Fixture Brand',
  'a repeated request does not overwrite what was saved'
);
commit;

-- The same request id under another account is that account's own request.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000d4', true);
select set_config('test.agent', 'yes', true);
insert into public.case_state(key, value)
select 'other_agent', public.create_selection_project(
  'Other agent project', array['00000000-0000-4000-8000-00000000f002']::uuid[],
  false, '', '', '', '', '', 'Other Client', 'OTHER-BUDGET',
  '00000000-0000-4000-8000-00000000aa01'
)::text;
select public.case_expect(
  (select value from public.case_state where key = 'other_agent')
    <> (select value from public.case_state where key = 'first'),
  'another account with the same request id gets its own selection'
);
select public.case_expect(
  (select count(*) from public.selection_private_details) = 1,
  'an agent sees only the private details of own selections'
);
commit;

-- 3. Who can read client and budget.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select public.set_selection_public(
  (select value::uuid from public.case_state where key = 'first'), true);
commit;
begin;
set local role anon;
select public.case_expect(
  (select count(*) from public.selections
   where id = (select value::uuid from public.case_state where key = 'first')
     and brand_name = 'Fixture Brand' and location = 'Fixture City') = 1,
  'a guest with the link reads the open details'
);
select public.case_expect(
  (select client_name is null and budget is null from public.selections
   where id = (select value::uuid from public.case_state where key = 'first')),
  'a guest with the link finds no client and no budget in the row'
);
select public.case_expect(
  public.case_refused(
    'select count(*) from public.selection_private_details',
    'permission denied'),
  'a guest cannot read the private details at all'
);
select public.case_expect(
  public.case_refused($q$
    select public.create_selection_project(
      'Guest', array[]::uuid[], false, '', '', '', '', '', '', '', null)
  $q$, 'permission denied'),
  'a guest cannot call the creation function'
);
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000c3', true);
select public.case_expect(
  (select count(*) from public.selections
   where id = (select value::uuid from public.case_state where key = 'first')) = 1,
  'the model in the selection still sees the selection'
);
select public.case_expect(
  (select count(*) from public.selection_private_details) = 0,
  'the model in the selection does not read client and budget'
);
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000b2', true);
select public.case_expect(
  (select count(*) from public.selection_private_details) = 0,
  'another account does not read client and budget'
);
select public.case_expect(
  public.case_refused($q$
    insert into public.selection_private_details(selection_id, client_name)
    select value::uuid, 'Forged' from public.case_state where key = 'first'
  $q$, 'row-level security'),
  'another account cannot write private details of a foreign selection'
);
update public.selection_private_details set budget = 'FORGED';
select set_config('test.admin', 'yes', true);
select public.case_expect(
  (select count(*) from public.selection_private_details
   where budget in ('FIXTURE-BUDGET', 'OTHER-BUDGET')) = 2,
  'an admin reads all private details and the foreign update changed nothing'
);
commit;

-- 4. Refusals leave nothing behind.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000b2', true);
select public.case_expect(
  public.case_refused($q$
    select public.create_selection_project(
      'No role', array['00000000-0000-4000-8000-00000000f001']::uuid[],
      false, '', 'Brand', '', '', '', 'Client', 'Budget',
      '00000000-0000-4000-8000-00000000bb01')
  $q$, 'Only casting agents and admins can create selections'),
  'an account without the agent role is refused'
);
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select set_config('test.agent', 'yes', true);
select public.case_expect(
  public.case_refused($q$
    select public.create_selection_project(
      '   ', array['00000000-0000-4000-8000-00000000f001']::uuid[],
      false, '', '', '', '', '', 'Client', 'Budget',
      '00000000-0000-4000-8000-00000000bb02')
  $q$, 'Selection title is required'),
  'an empty title is refused'
);
select public.case_expect(
  public.case_refused($q$
    select public.create_selection_project(
      'Too many',
      (select array_agg(id) from public.profiles
        where full_name like 'Fixture Model _%' and user_id is null
          and id::text like '00000000-0000-4000-8000-0000000010%'),
      false, '', '', '', '', '', 'Client', 'Budget',
      '00000000-0000-4000-8000-00000000bb03')
  $q$, 'Free plan allows up to 10 models in one selection'),
  'the free plan limit of profiles per selection is enforced'
);
commit;
begin;
select public.case_expect(
  (select count(*) from public.selections) = 2
  and (select count(*) from public.selection_private_details) = 2
  and (select count(*) from public.selections
        where client_request_id::text like '%bb0_') = 0,
  'a refused request leaves no selection, no items and no details'
);
commit;

-- The limit of selections on the free plan still applies.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select set_config('test.agent', 'yes', true);
select public.create_selection_project(
  'Second', array[]::uuid[], false, '', '', '', '', '', '', '',
  '00000000-0000-4000-8000-00000000aa02');
select public.create_selection_project(
  'Third', array[]::uuid[], false, '', '', '', '', '', '', '',
  '00000000-0000-4000-8000-00000000aa03');
select public.case_expect(
  public.case_refused($q$
    select public.create_selection_project(
      'Fourth', array[]::uuid[], false, '', '', '', '', '', 'Client', '',
      '00000000-0000-4000-8000-00000000aa04')
  $q$, 'Free plan allows up to 3 selections'),
  'the free plan limit of selections is enforced'
);
-- At the limit a repeated earlier request is still answered, not refused.
select public.case_expect(
  public.create_selection_project(
    'Third', array[]::uuid[], false, '', '', '', '', '', '', '',
    '00000000-0000-4000-8000-00000000aa03') is not null,
  'a repeat of an earlier request is answered even at the limit'
);
commit;

-- 5. Older app versions: they write through the old function or straight
--    into the table. Client and budget must not stay in the shared row.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000d4', true);
select set_config('test.agent', 'yes', true);
insert into public.case_state(key, value)
select 'old_rpc', public.create_selection_with_items(
  'Old client', array['00000000-0000-4000-8000-00000000f001']::uuid[],
  false, '')::text;
insert into public.selections(
  id, title, created_by, client_name, brand_name, budget
) values (
  '00000000-0000-4000-8000-00000000e009', 'Old direct insert',
  '00000000-0000-4000-8000-0000000000d4', 'Legacy Client', 'Legacy Brand',
  'LEGACY-BUDGET'
);
select public.case_expect(
  (select client_name is null and budget is null and brand_name = 'Legacy Brand'
   from public.selections
   where id = '00000000-0000-4000-8000-00000000e009'),
  'a direct insert keeps the brand and clears client and budget in the row'
);
select public.case_expect(
  (select client_name || '|' || budget from public.selection_private_details
   where selection_id = '00000000-0000-4000-8000-00000000e009')
    = 'Legacy Client|LEGACY-BUDGET',
  'a direct insert lands client and budget in the private details'
);
update public.selections set budget = 'NEW-BUDGET'
where id = '00000000-0000-4000-8000-00000000e009';
select public.case_expect(
  (select client_name || '|' || budget from public.selection_private_details
   where selection_id = '00000000-0000-4000-8000-00000000e009')
    = 'Legacy Client|NEW-BUDGET',
  'a direct update of one value keeps the other'
);
select public.case_expect(
  (select count(*) from public.selections
   where coalesce(client_name, '') <> '' or coalesce(budget, '') <> '') = 0,
  'no selection row holds client or budget'
);
commit;

-- 6. The manager's personal email and phone: only for a signed-in viewer of
--    the selection when the viewer and the manager follow each other.
insert into public.user_profiles(user_id, full_name, company_name, email, phone)
values (
  '00000000-0000-4000-8000-0000000000a1',
  'Fixture Agent', 'Fixture Agency', 'agent@example.invalid', '+00000000000'
);
begin;
set local role anon;
select public.case_expect(
  public.case_refused($q$
    select * from public.get_selection_manager_contact(
      (select value::uuid from public.case_state where key = 'first'))
  $q$, 'permission denied'),
  'a guest cannot ask for the manager contact'
);
commit;

create or replace function public.case_contact_rows(p_viewer text)
returns bigint language plpgsql as $$
declare
  v_count bigint;
begin
  set local role authenticated;
  perform set_config('test.uid', p_viewer, true);
  select count(*) into v_count
  from public.get_selection_manager_contact(
    (select value::uuid from public.case_state where key = 'first'));
  reset role;
  return v_count;
end;
$$;

select public.case_expect(
  public.case_contact_rows('00000000-0000-4000-8000-0000000000b2') = 0,
  'a signed-in viewer without subscriptions gets no contact'
);
insert into public.follows values
  ('00000000-0000-4000-8000-0000000000b2',
   '00000000-0000-4000-8000-0000000000a1');
select public.case_expect(
  public.case_contact_rows('00000000-0000-4000-8000-0000000000b2') = 0,
  'following the manager is not enough'
);
delete from public.follows;
insert into public.follows values
  ('00000000-0000-4000-8000-0000000000a1',
   '00000000-0000-4000-8000-0000000000b2');
select public.case_expect(
  public.case_contact_rows('00000000-0000-4000-8000-0000000000b2') = 0,
  'being followed by the manager is not enough'
);
insert into public.follows values
  ('00000000-0000-4000-8000-0000000000b2',
   '00000000-0000-4000-8000-0000000000a1');
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000b2', true);
select public.case_expect(
  (select email || '|' || phone from public.get_selection_manager_contact(
     (select value::uuid from public.case_state where key = 'first')))
    = 'agent@example.invalid|+00000000000',
  'a mutual subscriber gets the manager email and phone'
);
select public.case_expect(
  (select count(*) from public.user_profiles
    where user_id = '00000000-0000-4000-8000-0000000000a1') = 0,
  'a mutual subscriber still cannot read the account row itself'
);
commit;
select public.case_expect(
  public.case_contact_rows('00000000-0000-4000-8000-0000000000a1') = 0,
  'the manager is not answered about own selection'
);
insert into public.blocked_users values
  ('00000000-0000-4000-8000-0000000000a1',
   '00000000-0000-4000-8000-0000000000b2');
select public.case_expect(
  public.case_contact_rows('00000000-0000-4000-8000-0000000000b2') = 0,
  'a block stops the contact even with both subscriptions in place'
);
delete from public.blocked_users;

-- A selection that is not published: mutual subscription alone is not enough,
-- the viewer also has to be able to open the selection.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select public.set_selection_public(
  (select value::uuid from public.case_state where key = 'first'), false);
commit;
select public.case_expect(
  public.case_contact_rows('00000000-0000-4000-8000-0000000000b2') = 0,
  'no contact for a selection the viewer cannot open'
);
insert into public.follows values
  ('00000000-0000-4000-8000-0000000000c3',
   '00000000-0000-4000-8000-0000000000a1'),
  ('00000000-0000-4000-8000-0000000000a1',
   '00000000-0000-4000-8000-0000000000c3');
select public.case_expect(
  public.case_contact_rows('00000000-0000-4000-8000-0000000000c3') = 1,
  'a model in the selection who is a mutual subscriber gets the contact'
);

select 'selection project details cases passed' as result;

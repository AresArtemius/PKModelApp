-- Disposable local PostgreSQL only. No customer data.
-- Run after account_reports_fixture.sql, moderation_v2.sql and
-- sql/account_reports.sql (twice).
--
-- Every action runs under the role a real caller has (anon / authenticated),
-- never as the database owner. A moderator is a signed-in account with
-- test.admin = yes. A failed expectation raises and stops the run.
insert into auth.users(id) values
  ('00000000-0000-4000-8000-0000000000a1'),  -- first reporter
  ('00000000-0000-4000-8000-0000000000a2'),  -- second reporter
  ('00000000-0000-4000-8000-0000000000b1'),  -- reported, no profile at all
  ('00000000-0000-4000-8000-0000000000b2'),  -- reported, has a profile
  ('00000000-0000-4000-8000-0000000000c3'),  -- has no account card
  ('00000000-0000-4000-8000-0000000000d4');  -- moderator
insert into public.user_profiles
  (user_id, full_name, avatar_url, account_tag, account_tag_visibility) values
  ('00000000-0000-4000-8000-0000000000a1', 'First Reporter', '', 'first', 'public'),
  ('00000000-0000-4000-8000-0000000000a2', 'Second Reporter', '', 'second', 'public'),
  ('00000000-0000-4000-8000-0000000000b1', 'No Profile Account', 'https://example.invalid/b1.jpg', 'secret_tag', 'hidden'),
  ('00000000-0000-4000-8000-0000000000b2', 'Profile Owner', '', 'owner', 'public'),
  ('00000000-0000-4000-8000-0000000000d4', 'Moderator', '', 'mod', 'public');
-- The profile shares its id with its owner's account on purpose: a decision
-- about the account must not be taken for a decision about a profile.
insert into public.profiles(id, user_id, status, full_name) values
  ('00000000-0000-4000-8000-0000000000b2', '00000000-0000-4000-8000-0000000000b2', 'approved', 'Owner Profile'),
  ('00000000-0000-4000-8000-00000000e001', '00000000-0000-4000-8000-0000000000b2', 'approved', 'Reported Profile');
insert into public.posts(id, author_id, kind, body, visibility) values
  ('00000000-0000-4000-8000-00000000f001', '00000000-0000-4000-8000-0000000000b2', 'text', 'reported post', 'public');
insert into public.profile_reports(profile_id, reporter_user_id, reason) values
  ('00000000-0000-4000-8000-00000000e001', '00000000-0000-4000-8000-0000000000a1', 'fake');
insert into public.post_reports(post_id, reporter_user_id, reason) values
  ('00000000-0000-4000-8000-00000000f001', '00000000-0000-4000-8000-0000000000a1', 'spam');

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

-- What the cases read as the database owner, past row level security.
create or replace function public.case_reports(p_reported text)
returns text language sql security definer set row_security = off as $$
  select coalesce(string_agg(
    right(reporter_user_id::text, 2) || ':' || reason || ':' || status
      || ':' || comment, ' | ' order by reporter_user_id), '')
  from public.account_reports where reported_user_id = p_reported::uuid
$$;
create or replace function public.case_notes(p_user text, p_kind text)
returns text language sql security definer set row_security = off as $$
  select coalesce(string_agg(body, ' | ' order by body), '')
  from public.fixture_notifications
  where user_id = p_user::uuid and kind = p_kind
$$;

-- 0. What the script leaves installed.
select public.case_expect(
  (select c.relrowsecurity from pg_class c
   where c.oid = 'public.account_reports'::regclass),
  '0a row level security is on');
select public.case_expect(
  has_function_privilege('authenticated',
    'public.report_account(uuid, text, text)', 'execute')
  and not has_function_privilege('anon',
    'public.report_account(uuid, text, text)', 'execute'),
  '0b a signed-in account may report, a guest may not');
select public.case_expect(
  not has_table_privilege('authenticated', 'public.account_reports', 'insert')
  and not has_table_privilege('authenticated', 'public.account_reports', 'update')
  and not has_table_privilege('anon', 'public.account_reports', 'select')
  and not has_table_privilege('anon', 'public.account_reports', 'delete'),
  '0c reports are filed and decided only through the functions');

-- 1. A report on an account that has no profile.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select public.report_account('00000000-0000-4000-8000-0000000000b1', 'spam', '  sends ads  ');
commit;
select public.case_expect(
  public.case_reports('00000000-0000-4000-8000-0000000000b1') = 'a1:spam:open:sends ads',
  '1a the report is filed on the account, with the note trimmed');

-- 2. Who cannot report.
begin;
set local role anon;
select public.case_expect(
  public.case_refused(
    $q$select public.report_account('00000000-0000-4000-8000-0000000000b1', 'spam')$q$,
    'permission denied'),
  '2a a guest');
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select public.case_expect(
  public.case_refused(
    $q$select public.report_account('00000000-0000-4000-8000-0000000000a1', 'spam')$q$,
    'cannot report this account'),
  '2b nobody reports their own account');
select public.report_account('00000000-0000-4000-8000-0000000000c3', 'spam');
commit;
select public.case_expect(
  public.case_reports('00000000-0000-4000-8000-0000000000c3') = '',
  '2c an account that does not exist any more gets no report and no error');

-- 3. A second reporter, an empty reason, and the same reporter again.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a2', true);
select public.report_account('00000000-0000-4000-8000-0000000000b1', '  ', repeat('x', 600));
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select public.report_account('00000000-0000-4000-8000-0000000000b1', 'abuse', '');
commit;
select public.case_expect(
  public.case_reports('00000000-0000-4000-8000-0000000000b1')
    = 'a1:abuse:open: | a2:other:open:' || repeat('x', 500),
  '3a one report per reporter: the reason is replaced, an empty one is "other", the note is cut');

-- 4. The table itself is closed to accounts that are not moderators.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select public.case_expect(
  (select count(*) = 0 from public.account_reports),
  '4a a reporter does not read the table, not even their own report');
select public.case_expect(
  public.case_refused(
    $q$insert into public.account_reports(reported_user_id, reporter_user_id, reason)
       values ('00000000-0000-4000-8000-0000000000b2', '00000000-0000-4000-8000-0000000000a1', 'spam')$q$,
    'permission denied'),
  '4b nobody writes to the table directly');
select public.case_expect(
  (select count(*) = 0 from public.admin_list_reports(100)),
  '4c the moderator list is empty for an account that is not a moderator');
select public.case_expect(
  public.case_refused(
    $q$select public.admin_resolve_reports('account', '00000000-0000-4000-8000-0000000000b1', 'dismiss')$q$,
    'admins only'),
  '4d only a moderator decides');
delete from public.account_reports;
commit;
select public.case_expect(
  public.case_reports('00000000-0000-4000-8000-0000000000b1') like 'a1:abuse:open:%a2:other:open:%',
  '4e an account that is not a moderator deletes nothing');

-- 5. The moderator sees the account reports next to the others.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000d4', true);
select set_config('test.admin', 'yes', true);
select public.case_expect(
  (select count(*) = 2 from public.account_reports),
  '5a a moderator may count the open reports');
select public.case_expect(
  (select count(*) = 2
          and bool_and(r.report_table = 'account_reports')
          and bool_and(r.target_id = '00000000-0000-4000-8000-0000000000b1')
          and bool_and(r.author_id = '00000000-0000-4000-8000-0000000000b1')
          and bool_and(r.author_name = 'No Profile Account')
          and bool_and(r.author_tag = '')
          and bool_and(r.content_image = 'https://example.invalid/b1.jpg')
          and bool_and(not r.content_removed)
          and bool_and(not r.author_suspended)
          and bool_and(r.post_id is null)
          and string_agg(r.reporter_name, ', ' order by r.reporter_name)
              = 'First Reporter, Second Reporter'
   from public.admin_list_reports(100) r where r.kind = 'account'),
  '5b the account, its name and picture, the reporters; a hidden tag stays hidden');
select public.case_expect(
  (select string_agg(r.kind || ':' || r.report_table, ', ' order by r.kind)
            = 'post:post_reports, profile:profile_reports'
   from public.admin_list_reports(100) r where r.kind <> 'account'),
  '5c reports on posts and profiles are listed as before');
commit;

-- 6. "No violation": the reports are closed, the reporters are told, the
--    account is left alone.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000d4', true);
select set_config('test.admin', 'yes', true);
select public.case_expect(
  public.admin_resolve_reports('account', '00000000-0000-4000-8000-0000000000b1', 'dismiss') = 2,
  '6a both reports are decided at once');
commit;
select public.case_expect(
  public.case_reports('00000000-0000-4000-8000-0000000000b1')
    = 'a1:abuse:dismissed: | a2:other:dismissed:' || repeat('x', 500),
  '6b the reports are dismissed');
select public.case_expect(
  public.case_notes('00000000-0000-4000-8000-0000000000a1', 'report_resolved')
    = 'Мы проверили аккаунт и не нашли нарушений правил. Спасибо, что сообщили.'
  and public.case_notes('00000000-0000-4000-8000-0000000000a2', 'report_resolved')
    = 'Мы проверили аккаунт и не нашли нарушений правил. Спасибо, что сообщили.',
  '6c each reporter is told once');
select public.case_expect(
  (select count(*) = 0 from public.fixture_notifications
   where user_id = '00000000-0000-4000-8000-0000000000b1')
  and not public.user_is_suspended('00000000-0000-4000-8000-0000000000b1'),
  '6d the account is not told and not suspended');

-- 7. "Reviewed": closed without taking anything down. The profile that
--    shares its id with the account stays published.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select public.report_account('00000000-0000-4000-8000-0000000000b2', 'fake', 'not who they say');
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000d4', true);
select set_config('test.admin', 'yes', true);
select public.case_expect(
  public.admin_resolve_reports('account', '00000000-0000-4000-8000-0000000000b2', 'remove') = 1,
  '7a the report is decided');
commit;
select public.case_expect(
  public.case_reports('00000000-0000-4000-8000-0000000000b2') = 'a1:fake:resolved:not who they say',
  '7b the report is resolved');
select public.case_expect(
  (select string_agg(status, ',' order by id) = 'approved,approved' from public.profiles
   where user_id = '00000000-0000-4000-8000-0000000000b2'),
  '7c no profile of the account is taken down');
select public.case_expect(
  public.case_notes('00000000-0000-4000-8000-0000000000a1', 'report_resolved')
    like '%Мы рассмотрели вашу жалобу: меры приняты. Спасибо, что сообщили.%',
  '7d the reporter is told the report was acted on');
select public.case_expect(
  public.case_notes('00000000-0000-4000-8000-0000000000b2', 'content_removed') = ''
  and not public.user_is_suspended('00000000-0000-4000-8000-0000000000b2'),
  '7e the account gets no "content removed" notice and is not suspended');

-- 8. A dismissed report can be filed again; "suspend" then suspends the account.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select public.report_account('00000000-0000-4000-8000-0000000000b1', 'abuse', 'again');
commit;
select public.case_expect(
  public.case_reports('00000000-0000-4000-8000-0000000000b1')
    = 'a1:abuse:open:again | a2:other:dismissed:' || repeat('x', 500),
  '8a only the repeated report is open again');
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000d4', true);
select set_config('test.admin', 'yes', true);
select public.case_expect(
  public.admin_resolve_reports('account', '00000000-0000-4000-8000-0000000000b1', 'remove_and_suspend') = 1,
  '8b one open report is decided');
commit;
select public.case_expect(
  public.user_is_suspended('00000000-0000-4000-8000-0000000000b1')
  and (select reason = 'Жалоба: аккаунт' from public.user_suspensions
       where user_id = '00000000-0000-4000-8000-0000000000b1'),
  '8c the account is suspended, with the reason on record');
select public.case_expect(
  public.case_reports('00000000-0000-4000-8000-0000000000b1')
    = 'a1:abuse:resolved:again | a2:other:dismissed:' || repeat('x', 500),
  '8d the open report is resolved, the dismissed one keeps its outcome');

-- 9. The other kinds work as before; an unknown kind is refused.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000d4', true);
select set_config('test.admin', 'yes', true);
select public.case_expect(
  public.admin_resolve_reports('profile', '00000000-0000-4000-8000-00000000e001', 'remove') = 1,
  '9a a report on a profile is decided');
select public.case_expect(
  public.admin_resolve_reports('post', '00000000-0000-4000-8000-00000000f001', 'dismiss') = 1,
  '9b a report on a post is decided');
select public.case_expect(
  public.case_refused(
    $q$select public.admin_resolve_reports('page', '00000000-0000-4000-8000-0000000000b1', 'dismiss')$q$,
    'unknown kind'),
  '9c an unknown kind is refused');
commit;
select public.case_expect(
  (select status = 'rejected' from public.profiles
   where id = '00000000-0000-4000-8000-00000000e001')
  and (select status = 'approved' from public.profiles
       where id = '00000000-0000-4000-8000-0000000000b2')
  and (select status = 'resolved' from public.profile_reports
       where profile_id = '00000000-0000-4000-8000-00000000e001'),
  '9d the reported profile is taken down, the other one stays');
select public.case_expect(
  (select status = 'dismissed' from public.post_reports
   where post_id = '00000000-0000-4000-8000-00000000f001')
  and (select deleted_at is null from public.posts
       where id = '00000000-0000-4000-8000-00000000f001'),
  '9e the post report is dismissed and the post stays');
select public.case_expect(
  public.case_notes('00000000-0000-4000-8000-0000000000b2', 'content_removed')
    like '%Ваша анкета снята с публикации%',
  '9f the owner is told about the profile that was taken down');

-- 10. A moderator may delete a report row (a test report, a mistake): the
--     row goes, nobody is notified, the other reports stay.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000d4', true);
select set_config('test.admin', 'yes', true);
with gone as (
  delete from public.account_reports
   where reported_user_id = '00000000-0000-4000-8000-0000000000b1'
     and reporter_user_id = '00000000-0000-4000-8000-0000000000a2'
  returning id
)
select public.case_expect(
  (select count(*) = 1 from gone),
  '10a a moderator deletes one report row');
commit;
select public.case_expect(
  public.case_reports('00000000-0000-4000-8000-0000000000b1') like 'a1:%'
  and public.case_reports('00000000-0000-4000-8000-0000000000b1') not like '%a2:%',
  '10b only that row is gone');

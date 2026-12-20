-- Disposable local PostgreSQL only. No customer data.
-- The moderator's queue and decisions: what the list keeps under its limit,
-- which statuses still wait for a decision, what a second decision on the
-- same target does, and what happens when the content is already gone.
-- Run after feed_privacy_fixture.sql, feed_mvp.sql, feed_reposts.sql,
-- feed_recommendations.sql, feed_post_page.sql, feed_delete_post.sql,
-- feed_comments.sql, account_reports_fixture.sql, moderation_v2.sql and
-- sql/account_reports.sql (twice).
--
-- Every action runs under the role a real caller has, never as the database
-- owner. A moderator is a signed-in account with test.admin = yes. A failed
-- expectation raises and stops the run.
insert into auth.users(id) values
  ('00000000-0000-4000-8000-0000000000a1'),  -- first reporter
  ('00000000-0000-4000-8000-0000000000a2'),  -- second reporter
  ('00000000-0000-4000-8000-0000000000b2'),  -- author of everything reported
  ('00000000-0000-4000-8000-0000000000d4'),  -- moderator
  ('00000000-0000-4000-8000-0000000000d5');  -- second moderator
insert into public.user_profiles
  (user_id, full_name, avatar_url, account_tag, account_tag_visibility) values
  ('00000000-0000-4000-8000-0000000000a1', 'First Reporter', '', 'first', 'public'),
  ('00000000-0000-4000-8000-0000000000a2', 'Second Reporter', '', 'second', 'public'),
  ('00000000-0000-4000-8000-0000000000b2', 'Author', '', 'author', 'public');
insert into public.profiles(id, user_id, status, full_name) values
  ('00000000-0000-4000-8000-00000000e001', '00000000-0000-4000-8000-0000000000b2', 'approved', 'Published Profile'),
  ('00000000-0000-4000-8000-00000000e002', '00000000-0000-4000-8000-0000000000b2', 'pending', 'Profile In Review');
insert into public.posts(id, author_id, kind, body, visibility) values
  ('00000000-0000-4000-8000-00000000f001', '00000000-0000-4000-8000-0000000000b2', 'text', 'oldest open', 'public'),
  ('00000000-0000-4000-8000-00000000f002', '00000000-0000-4000-8000-0000000000b2', 'text', 'decided two days ago', 'public'),
  ('00000000-0000-4000-8000-00000000f003', '00000000-0000-4000-8000-0000000000b2', 'text', 'decided yesterday', 'public'),
  ('00000000-0000-4000-8000-00000000f004', '00000000-0000-4000-8000-0000000000b2', 'text', 'in review', 'public'),
  ('00000000-0000-4000-8000-00000000f005', '00000000-0000-4000-8000-0000000000b2', 'text', 'post with a comment', 'public');
insert into public.post_comments(id, post_id, author_id, body) values
  ('00000000-0000-4000-8000-00000000c001', '00000000-0000-4000-8000-00000000f005',
   '00000000-0000-4000-8000-0000000000b2', 'reported comment');

create or replace function public.case_expect(p_ok boolean, p_name text)
returns void language plpgsql as $$
begin
  if p_ok is not true then
    raise exception 'CASE FAILED: %', p_name;
  end if;
end;
$$;

-- What the cases read as the database owner, past row level security.
create or replace function public.case_notes(p_user text, p_kind text)
returns text language sql security definer set row_security = off as $$
  select coalesce(string_agg(body, ' | ' order by body), '')
  from public.fixture_notifications
  where user_id = p_user::uuid and kind = p_kind
$$;
create or replace function public.case_note_count(p_user text, p_kind text)
returns integer language sql security definer set row_security = off as $$
  select count(*)::integer from public.fixture_notifications
  where user_id = p_user::uuid and kind = p_kind
$$;
create or replace function public.case_post_reports(p_post text)
returns text language sql security definer set row_security = off as $$
  select coalesce(string_agg(right(reporter_user_id::text, 2) || ':' || status,
    ' | ' order by reporter_user_id), '')
  from public.post_reports where post_id = p_post::uuid
$$;

-- 1. The queue under a limit. One report has waited three days, one is being
--    looked at, two newer ones are already decided.
insert into public.post_reports(post_id, reporter_user_id, reason, status, created_at) values
  ('00000000-0000-4000-8000-00000000f001', '00000000-0000-4000-8000-0000000000a1', 'spam', 'open', now() - interval '3 days'),
  ('00000000-0000-4000-8000-00000000f002', '00000000-0000-4000-8000-0000000000a1', 'spam', 'dismissed', now() - interval '2 days'),
  ('00000000-0000-4000-8000-00000000f003', '00000000-0000-4000-8000-0000000000a1', 'spam', 'resolved', now() - interval '1 day'),
  ('00000000-0000-4000-8000-00000000f004', '00000000-0000-4000-8000-0000000000a1', 'spam', 'in_review', now() - interval '2 hours');
insert into public.profile_reports(profile_id, reporter_user_id, reason, status, created_at) values
  ('00000000-0000-4000-8000-00000000e001', '00000000-0000-4000-8000-0000000000a1', 'fake', 'reviewing', now() - interval '5 hours');
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000d4', true);
select set_config('test.admin', 'yes', true);
select public.case_expect(
  (select string_agg(r.status, ',' order by r.n) = 'open,reviewing,in_review'
   from (select status, row_number() over () as n
         from public.admin_list_reports(3)) r),
  '1a under a limit the list keeps what waits for a decision, the oldest first');
select public.case_expect(
  (select string_agg(r.content_text, ',' order by r.n)
            = 'oldest open,Published Profile,in review,decided yesterday,decided two days ago'
   from (select content_text, row_number() over () as n
         from public.admin_list_reports(100)) r),
  '1b the decided reports follow, the newest first');
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select public.case_expect(
  (select count(*) = 0 from public.admin_list_reports(100)),
  '1c an account that is not a moderator gets an empty list');
commit;

-- 2. A decision closes every report that waits, whatever it is called, and
--    leaves an earlier outcome on the same target as it was.
insert into public.post_reports(post_id, reporter_user_id, reason, status, created_at) values
  ('00000000-0000-4000-8000-00000000f002', '00000000-0000-4000-8000-0000000000a2', 'abuse', 'in_review', now());
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000d4', true);
select set_config('test.admin', 'yes', true);
select public.case_expect(
  public.admin_resolve_reports('post', '00000000-0000-4000-8000-00000000f002', 'remove') = 1,
  '2a the report that is being looked at is decided');
select public.case_expect(
  public.admin_resolve_reports('profile', '00000000-0000-4000-8000-00000000e001', 'dismiss') = 1,
  '2b the same for a profile report in the status "reviewing"');
commit;
select public.case_expect(
  public.case_post_reports('00000000-0000-4000-8000-00000000f002') = 'a1:dismissed | a2:resolved',
  '2c the earlier "no violation" stays in the history');
select public.case_expect(
  (select status = 'dismissed' from public.profile_reports
   where profile_id = '00000000-0000-4000-8000-00000000e001')
  and (select status = 'approved' from public.profiles
       where id = '00000000-0000-4000-8000-00000000e001'),
  '2d the profile report is dismissed and the profile stays published');
select public.case_expect(
  public.case_note_count('00000000-0000-4000-8000-0000000000a1', 'report_resolved') = 1
  and public.case_note_count('00000000-0000-4000-8000-0000000000a2', 'report_resolved') = 1,
  '2e only the reporters whose reports were decided now are told');
select public.case_expect(
  (select deleted_at is not null from public.posts
   where id = '00000000-0000-4000-8000-00000000f002')
  and public.case_note_count('00000000-0000-4000-8000-0000000000b2', 'content_removed') = 1,
  '2f the post is deleted and its author is told once');

-- 3. A second decision on the same target changes nothing. The first
--    moderator found no violation; the second one, with a stale screen,
--    asks to delete the post and then to suspend the author.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000d4', true);
select set_config('test.admin', 'yes', true);
select public.case_expect(
  public.admin_resolve_reports('post', '00000000-0000-4000-8000-00000000f001', 'dismiss') = 1,
  '3a the first decision: no violation');
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000d5', true);
select set_config('test.admin', 'yes', true);
select public.case_expect(
  public.admin_resolve_reports('post', '00000000-0000-4000-8000-00000000f001', 'remove') = 0,
  '3b the second decision finds nothing to decide');
select public.case_expect(
  public.admin_resolve_reports('post', '00000000-0000-4000-8000-00000000f001', 'remove_and_suspend') = 0,
  '3c and so does a third one');
commit;
select public.case_expect(
  (select deleted_at is null from public.posts
   where id = '00000000-0000-4000-8000-00000000f001'),
  '3d the post the first moderator left alone is still there');
select public.case_expect(
  not public.user_is_suspended('00000000-0000-4000-8000-0000000000b2'),
  '3e the author is not suspended');
select public.case_expect(
  public.case_note_count('00000000-0000-4000-8000-0000000000b2', 'content_removed') = 1,
  '3f the author is not told that this post was deleted');
select public.case_expect(
  public.case_post_reports('00000000-0000-4000-8000-00000000f001') = 'a1:dismissed',
  '3g the outcome of the first decision is not rewritten');
select public.case_expect(
  public.case_note_count('00000000-0000-4000-8000-0000000000a1', 'report_resolved') = 2,
  '3h the reporter is not told a second time');

-- 4. The comment is already gone (its author deleted it). Two reports on it,
--    one of them filed the old way, as a post report that names the comment;
--    both come from the same reporter.
insert into public.comment_reports
  (comment_id, post_id, comment_author_id, comment_body, reporter_user_id, reason) values
  ('00000000-0000-4000-8000-00000000c001', '00000000-0000-4000-8000-00000000f005',
   '00000000-0000-4000-8000-0000000000b2', 'reported comment',
   '00000000-0000-4000-8000-0000000000a2', 'abuse');
insert into public.post_reports(post_id, reporter_user_id, reason, comment) values
  ('00000000-0000-4000-8000-00000000f005', '00000000-0000-4000-8000-0000000000a2', 'abuse',
   'Комментарий Author (00000000-0000-4000-8000-00000000c001): «reported comment»');
select public.case_expect(
  public.moderation_legacy_comment_id(
    'Комментарий Author (00000000-0000-4000-8000-00000000c001): «reported comment»')
    = '00000000-0000-4000-8000-00000000c001',
  '4a the old-style report is read as a report on the comment');
delete from public.post_comments where id = '00000000-0000-4000-8000-00000000c001';
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000d4', true);
select set_config('test.admin', 'yes', true);
select public.case_expect(
  (select count(*) = 2 and bool_and(r.content_removed) and bool_and(r.kind = 'comment')
          and bool_and(r.author_id = '00000000-0000-4000-8000-0000000000b2')
          and bool_and(r.content_text = 'reported comment')
   from public.admin_list_reports(100) r
   where r.target_id = '00000000-0000-4000-8000-00000000c001'),
  '4b both reports are shown on the comment, marked as already gone, with its text and author');
select public.case_expect(
  public.admin_resolve_reports('comment', '00000000-0000-4000-8000-00000000c001', 'remove') = 2,
  '4c "close the reports" decides both');
commit;
select public.case_expect(
  (select status = 'resolved' from public.comment_reports
   where comment_id = '00000000-0000-4000-8000-00000000c001')
  and public.case_post_reports('00000000-0000-4000-8000-00000000f005') = 'a2:resolved',
  '4d both are resolved');
select public.case_expect(
  public.case_notes('00000000-0000-4000-8000-0000000000a2', 'report_resolved')
    like '%Мы рассмотрели вашу жалобу: комментарий удалён. Спасибо, что сообщили.%'
  and public.case_note_count('00000000-0000-4000-8000-0000000000a2', 'report_resolved') = 2,
  '4e the reporter is told once, although two reports were closed');
select public.case_expect(
  public.case_note_count('00000000-0000-4000-8000-0000000000b2', 'content_removed') = 1
  and (select deleted_at is null from public.posts
       where id = '00000000-0000-4000-8000-00000000f005'),
  '4f the author gets no "deleted by a moderator" notice and the post stays');

-- 5. A report on a profile that is not published (it went back to review).
insert into public.profile_reports(profile_id, reporter_user_id, reason) values
  ('00000000-0000-4000-8000-00000000e002', '00000000-0000-4000-8000-0000000000a1', 'fake');
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000d4', true);
select set_config('test.admin', 'yes', true);
select public.case_expect(
  (select r.content_removed from public.admin_list_reports(100) r
   where r.target_id = '00000000-0000-4000-8000-00000000e002'),
  '5a the list marks it as not published');
select public.case_expect(
  public.admin_resolve_reports('profile', '00000000-0000-4000-8000-00000000e002', 'remove') = 1,
  '5b the report is closed');
commit;
select public.case_expect(
  (select status = 'pending' and moderation_comment is null from public.profiles
   where id = '00000000-0000-4000-8000-00000000e002'),
  '5c the profile stays in the review queue, untouched');
select public.case_expect(
  public.case_note_count('00000000-0000-4000-8000-0000000000b2', 'content_removed') = 1,
  '5d its owner is not told that it was taken down');

-- 6. A moderator deletes one report row (a test report, a mistake): the
--    other reports on the same target stay. An account that is not a
--    moderator deletes nothing.
--    On Supabase a signed-in account has table rights by default and the row
--    rules decide; the local database gets the same rights here.
grant select, insert, update, delete
  on public.post_reports, public.comment_reports to authenticated;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a2', true);
delete from public.post_reports where post_id = '00000000-0000-4000-8000-00000000f002';
delete from public.comment_reports where comment_id = '00000000-0000-4000-8000-00000000c001';
commit;
select public.case_expect(
  public.case_post_reports('00000000-0000-4000-8000-00000000f002') = 'a1:dismissed | a2:resolved'
  and (select count(*) = 1 from public.comment_reports
       where comment_id = '00000000-0000-4000-8000-00000000c001'),
  '6a an account that is not a moderator deletes nothing, not even its own report');
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000d4', true);
select set_config('test.admin', 'yes', true);
with gone as (
  delete from public.post_reports
   where post_id = '00000000-0000-4000-8000-00000000f002'
     and reporter_user_id = '00000000-0000-4000-8000-0000000000a2'
  returning id
)
select public.case_expect((select count(*) = 1 from gone),
  '6b a moderator deletes a post report');
with gone as (
  delete from public.comment_reports
   where comment_id = '00000000-0000-4000-8000-00000000c001'
  returning id
)
select public.case_expect((select count(*) = 1 from gone),
  '6c and a comment report');
commit;
select public.case_expect(
  public.case_post_reports('00000000-0000-4000-8000-00000000f002') = 'a1:dismissed',
  '6d the other report on the same post stays');

-- 7. A comment that is still there: the decision deletes it, its author and
--    the reporter are told.
insert into public.post_comments(id, post_id, author_id, body) values
  ('00000000-0000-4000-8000-00000000c002', '00000000-0000-4000-8000-00000000f005',
   '00000000-0000-4000-8000-0000000000b2', 'second comment');
insert into public.comment_reports
  (comment_id, post_id, comment_author_id, comment_body, reporter_user_id, reason) values
  ('00000000-0000-4000-8000-00000000c002', '00000000-0000-4000-8000-00000000f005',
   '00000000-0000-4000-8000-0000000000b2', 'second comment',
   '00000000-0000-4000-8000-0000000000a1', 'abuse');
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000d4', true);
select set_config('test.admin', 'yes', true);
select public.case_expect(
  (select not r.content_removed from public.admin_list_reports(100) r
   where r.target_id = '00000000-0000-4000-8000-00000000c002'),
  '7a the list shows the comment as still there');
select public.case_expect(
  public.admin_resolve_reports('comment', '00000000-0000-4000-8000-00000000c002', 'remove') = 1,
  '7b the report is decided');
commit;
select public.case_expect(
  (select count(*) = 0 from public.post_comments
   where id = '00000000-0000-4000-8000-00000000c002'),
  '7c the comment is deleted');
select public.case_expect(
  public.case_note_count('00000000-0000-4000-8000-0000000000b2', 'content_removed') = 2
  and public.case_notes('00000000-0000-4000-8000-0000000000b2', 'content_removed')
      like '%Ваш комментарий удалён за нарушение правил%',
  '7d its author is told');
select public.case_expect(
  public.case_notes('00000000-0000-4000-8000-0000000000a1', 'report_resolved')
    like '%Мы рассмотрели вашу жалобу: комментарий удалён. Спасибо, что сообщили.%',
  '7e the reporter is told');

-- Disposable local PostgreSQL only. No customer data.
-- Run after feed_privacy_fixture.sql, feed_mvp.sql, feed_reposts.sql,
-- feed_recommendations.sql, feed_post_page.sql, feed_delete_post.sql,
-- feed_comments.sql, account_reports_fixture.sql and moderation_v2.sql.
--
-- What a visitor without an account gets from the page of one post
-- (/post/<id>): the app opens that page to a guest, and these cases hold the
-- server to showing a guest only what was published for everyone.
-- Every action runs under the role a real caller has (anon / authenticated),
-- never as the database owner. A failed expectation raises and stops the run.
insert into auth.users(id) values
  ('00000000-0000-4000-8000-0000000000a1'),  -- author
  ('00000000-0000-4000-8000-0000000000a2'),  -- suspended author
  ('00000000-0000-4000-8000-0000000000f1');  -- follows the author
insert into public.user_profiles(user_id, full_name, account_tag, account_tag_visibility) values
  ('00000000-0000-4000-8000-0000000000a1', 'Author', 'author', 'public'),
  ('00000000-0000-4000-8000-0000000000a2', 'Suspended Author', 'gone', 'public'),
  ('00000000-0000-4000-8000-0000000000f1', 'Follower', 'follower', 'public');
-- As on the server: the trigger that switches comments off for a minor's
-- profile reads the profile's age; the shared fixture has no such column.
alter table public.profiles add column if not exists age integer;
insert into public.profiles(id, user_id, status, full_name) values
  ('00000000-0000-4000-8000-00000000b001', '00000000-0000-4000-8000-0000000000a1', 'approved', 'Published Profile'),
  ('00000000-0000-4000-8000-00000000b002', '00000000-0000-4000-8000-0000000000a1', 'pending', 'Unpublished Profile');
insert into public.posts(id, author_id, kind, body, visibility, profile_id, deleted_at) values
  ('00000000-0000-4000-8000-00000000e001', '00000000-0000-4000-8000-0000000000a1', 'text', 'for everyone', 'public', null, null),
  ('00000000-0000-4000-8000-00000000e002', '00000000-0000-4000-8000-0000000000a1', 'text', 'for followers', 'followers', null, null),
  ('00000000-0000-4000-8000-00000000e003', '00000000-0000-4000-8000-0000000000a1', 'text', 'deleted', 'public', null, now()),
  ('00000000-0000-4000-8000-00000000e004', '00000000-0000-4000-8000-0000000000a2', 'text', 'by a suspended author', 'public', null, null),
  ('00000000-0000-4000-8000-00000000e005', '00000000-0000-4000-8000-0000000000a1', 'text', 'about an unpublished profile', 'public', '00000000-0000-4000-8000-00000000b002', null),
  ('00000000-0000-4000-8000-00000000e006', '00000000-0000-4000-8000-0000000000a1', 'text', 'about a published profile', 'public', '00000000-0000-4000-8000-00000000b001', null),
  ('00000000-0000-4000-8000-00000000e007', '00000000-0000-4000-8000-0000000000a1', 'text', 'private', 'private', null, null);
insert into public.follows(follower_id, followee_id) values
  ('00000000-0000-4000-8000-0000000000f1', '00000000-0000-4000-8000-0000000000a1');
insert into public.user_suspensions(user_id, reason) values
  ('00000000-0000-4000-8000-0000000000a2', 'case');
insert into public.post_comments(post_id, author_id, body) values
  ('00000000-0000-4000-8000-00000000e001', '00000000-0000-4000-8000-0000000000f1', 'a comment for everyone'),
  ('00000000-0000-4000-8000-00000000e002', '00000000-0000-4000-8000-0000000000f1', 'a comment for followers');

-- As on Supabase: a table in "public" is granted to anon and authenticated
-- at the table level, and what a caller gets is decided by the row rules. A
-- plain test database has no such grants, and the comments function runs
-- with the caller's rights.
grant select on public.posts, public.post_comments, public.user_profiles
  to anon, authenticated;
grant insert on public.post_comments, public.post_likes to anon, authenticated;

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

-- The page of one post, as the app asks for it; runs with the caller's rights.
create or replace function public.case_post(p_post text)
returns text language sql as $$
  select coalesce(string_agg(f.body || '|liked=' || f.liked || '|saved=' || f.saved, ';'), '')
  from public.get_feed(null, null, 20, 'post:' || p_post) f;
$$;

-- 1. A guest: only what was published for everyone.
begin;
set local role anon;
select set_config('test.uid', '', true);
select set_config('test.admin', '', true);
select public.case_expect(
  public.case_post('00000000-0000-4000-8000-00000000e001') = 'for everyone|liked=false|saved=false',
  '1a a guest reads a post published for everyone');
select public.case_expect(
  public.case_post('00000000-0000-4000-8000-00000000e002') = '',
  '1b a post for followers is not shown to a guest');
select public.case_expect(
  public.case_post('00000000-0000-4000-8000-00000000e003') = '',
  '1c a deleted post is not shown to a guest');
select public.case_expect(
  public.case_post('00000000-0000-4000-8000-00000000e004') = '',
  '1d a post by a suspended author is not shown to a guest');
select public.case_expect(
  public.case_post('00000000-0000-4000-8000-00000000e005') = '',
  '1e a post about a profile that is not published is not shown to a guest');
select public.case_expect(
  public.case_post('00000000-0000-4000-8000-00000000e006') = 'about a published profile|liked=false|saved=false',
  '1f a post about a published profile is shown to a guest');
select public.case_expect(
  public.case_post('00000000-0000-4000-8000-00000000e007') = '',
  '1g a private post is not shown to a guest');
select public.case_expect(
  public.case_post('00000000-0000-4000-8000-0000000000ff') = '',
  '1h an unknown post is an empty answer, not an error');

-- 2. Comments follow the post; a guest writes nothing.
select public.case_expect(
  (select string_agg(c.body, ';') from public.list_post_comments('00000000-0000-4000-8000-00000000e001', 100) c)
    = 'a comment for everyone',
  '2a a guest reads the comments of a post for everyone');
select public.case_expect(
  (select count(*) from public.list_post_comments('00000000-0000-4000-8000-00000000e002', 100)) = 0,
  '2a2 and none of a post for followers');
select public.case_expect(
  public.case_refused(
    $q$insert into public.post_comments(post_id, author_id, body)
       values ('00000000-0000-4000-8000-00000000e001',
               '00000000-0000-4000-8000-0000000000f1', 'from a guest')$q$,
    'post_comments'),
  '2b a guest cannot comment');
select public.case_expect(
  public.case_refused(
    $q$insert into public.post_likes(post_id, user_id)
       values ('00000000-0000-4000-8000-00000000e001',
               '00000000-0000-4000-8000-0000000000f1')$q$,
    'post_likes'),
  '2c a guest cannot like');
commit;

-- 3. The same posts for an account that follows the author: the post for
--    followers exists and is hidden from the guest only.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000f1', true);
select set_config('test.admin', '', true);
select public.case_expect(
  public.case_post('00000000-0000-4000-8000-00000000e002') = 'for followers|liked=false|saved=false',
  '3a a follower reads the post for followers');
select public.case_expect(
  public.case_post('00000000-0000-4000-8000-00000000e004') = ''
  and public.case_post('00000000-0000-4000-8000-00000000e007') = '',
  '3b a suspended author and a private post stay hidden from a follower too');
commit;

-- Disposable local PostgreSQL only. No customer data.
-- The moderation queue: who gets it, which profiles are in it and whether a
-- row carries everything an approval writes back.
-- Self-contained: run this file's fixture part, then
-- sql/moderation_queue_full_rows.sql (twice), then the cases. The runner
-- splits the file at the line "-- CASES".
create schema if not exists auth;
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated; end if;
end;
$$;
create type public.profile_status as enum ('draft', 'pending', 'approved', 'rejected');
create table public.profiles (
  id uuid primary key,
  user_id uuid,
  full_name text,
  city text,
  country text,
  resume text,
  status public.profile_status not null default 'draft',
  moderation_comment text,
  photo_urls text[] not null default '{}',
  photo_category_labels text[] not null default '{}',
  cover_photo_url text not null default '',
  cover_photo_focal_x double precision not null default 0,
  cover_photo_focal_y double precision not null default -0.72,
  video_urls text[] not null default '{}',
  video_preview_urls text[] not null default '{}',
  video_category_labels text[] not null default '{}',
  showreel_url text not null default '',
  showreel_preview_url text not null default '',
  pending_photo_urls text[] not null default '{}',
  pending_photo_category_labels text[] not null default '{}',
  pending_cover_photo_url text not null default '',
  pending_cover_photo_focal_x double precision not null default 0,
  pending_cover_photo_focal_y double precision not null default -0.72,
  pending_video_urls text[] not null default '{}',
  pending_video_preview_urls text[] not null default '{}',
  pending_video_category_labels text[] not null default '{}',
  pending_showreel_url text not null default '',
  pending_showreel_preview_url text not null default '',
  has_pending_media boolean not null default false
);
-- As on the server, the moderator check answers yes or no, never "unknown".
create function public.current_user_is_admin() returns boolean
language sql stable as $$
  select coalesce(current_setting('test.admin', true) = 'yes', false)
$$;
-- The queue as it was: a fixed list of columns.
create function public.pending_profiles_for_moderation()
returns table (id uuid, full_name text, status text, photo_urls text[])
language sql security definer set search_path = public as $$
  select p.id, p.full_name, p.status::text, p.photo_urls
  from public.profiles p where p.status = 'pending'
$$;

-- CASES
insert into public.profiles
  (id, full_name, status, photo_urls, photo_category_labels,
   cover_photo_url, cover_photo_focal_x, cover_photo_focal_y,
   video_urls, video_category_labels, showreel_url, showreel_preview_url,
   pending_photo_urls, pending_photo_category_labels,
   pending_cover_photo_focal_x, pending_showreel_url) values
  ('00000000-0000-4000-8000-000000000001', 'Waiting One', 'pending',
   array['p1', 'p2'], array['Снепы', 'Реклама'], 'p2', 0.25, -0.4,
   array['v1'], array['Шоурил'], 'v1', 'v1-cover',
   array['p3'], array['Полароиды'], 0.1, 'v2'),
  ('00000000-0000-4000-8000-000000000002', 'Waiting Two', 'pending',
   '{}', '{}', '', 0, -0.72, '{}', '{}', '', '', '{}', '{}', 0, ''),
  ('00000000-0000-4000-8000-000000000003', 'Published', 'approved',
   array['a1'], array['Портфолио'], 'a1', 0, -0.72, '{}', '{}', '', '', '{}', '{}', 0, ''),
  ('00000000-0000-4000-8000-000000000004', 'Refused', 'rejected',
   '{}', '{}', '', 0, -0.72, '{}', '{}', '', '', '{}', '{}', 0, ''),
  ('00000000-0000-4000-8000-000000000005', 'Draft', 'draft',
   '{}', '{}', '', 0, -0.72, '{}', '{}', '', '', '{}', '{}', 0, '');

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

-- 0. What the script leaves installed.
select public.case_expect(
  (select p.prorettype = 'public.profiles'::regtype and p.proretset
   from pg_proc p
   where p.oid = 'public.pending_profiles_for_moderation()'::regprocedure),
  '0a the queue answers with whole profile rows');
select public.case_expect(
  has_function_privilege('authenticated',
    'public.pending_profiles_for_moderation()', 'execute')
  and not has_function_privilege('anon',
    'public.pending_profiles_for_moderation()', 'execute'),
  '0b a signed-in account may call it, a guest may not');

-- 1. Who gets the queue.
begin;
set local role authenticated;
select public.case_expect(
  public.case_refused(
    $q$select count(*) from public.pending_profiles_for_moderation()$q$,
    'Only admins can view profile moderation'),
  '1a an account that is not a moderator is refused');
commit;
begin;
set local role anon;
select public.case_expect(
  public.case_refused(
    $q$select count(*) from public.pending_profiles_for_moderation()$q$,
    'permission denied'),
  '1b a guest cannot call it at all');
commit;

-- 2. What is in the queue.
begin;
set local role authenticated;
select set_config('test.admin', 'yes', true);
select public.case_expect(
  (select string_agg(q.full_name, ', ' order by q.n) = 'Waiting Two, Waiting One'
   from (select full_name, row_number() over () as n
         from public.pending_profiles_for_moderation()) q),
  '2a only the profiles that wait for a decision, the newest id first');
select public.case_expect(
  (select q.photo_category_labels = array['Снепы', 'Реклама']
          and q.pending_photo_category_labels = array['Полароиды']
          and q.video_category_labels = array['Шоурил']
          and q.cover_photo_url = 'p2'
          and q.cover_photo_focal_x = 0.25 and q.cover_photo_focal_y = -0.4
          and q.pending_cover_photo_focal_x = 0.1
          and q.showreel_url = 'v1' and q.showreel_preview_url = 'v1-cover'
          and q.pending_showreel_url = 'v2'
          and q.status::text = 'pending'
   from public.pending_profiles_for_moderation() q
   where q.id = '00000000-0000-4000-8000-000000000001'),
  '2b a row carries the section labels, the cover framing and the showreel');
commit;

-- 3. The queue is cut at 200 profiles.
insert into public.profiles(id, full_name, status)
select ('00000000-0000-4000-9000-' || lpad(g::text, 12, '0'))::uuid, 'Bulk ' || g, 'pending'
from generate_series(1, 205) g;
begin;
set local role authenticated;
select set_config('test.admin', 'yes', true);
select public.case_expect(
  (select count(*) = 200 from public.pending_profiles_for_moderation()),
  '3a no more than 200 at a time');
commit;

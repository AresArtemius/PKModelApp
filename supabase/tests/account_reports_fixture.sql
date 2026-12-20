-- Disposable local PostgreSQL only. No customer data.
-- What sql/moderation_v2.sql and sql/account_reports.sql need on top of
-- feed_privacy_fixture.sql and the feed files: the table of profile reports
-- and a place where notifications land.
-- Run feed_privacy_fixture.sql, feed_mvp.sql, feed_reposts.sql,
-- feed_recommendations.sql, feed_post_page.sql, feed_delete_post.sql,
-- feed_comments.sql, this file, moderation_v2.sql, account_reports.sql
-- (twice), then account_reports_cases.sql.
create table if not exists public.profile_reports (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.profiles(id) on delete cascade,
  reporter_user_id uuid not null references auth.users(id) on delete cascade,
  reason text not null,
  comment text not null default '',
  status text not null default 'open'
    check (status in ('open', 'reviewing', 'resolved', 'dismissed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.user_profiles add column if not exists email text;
alter table public.blocked_users add column if not exists created_at timestamptz not null default now();
alter table public.blocked_users add column if not exists blocked_profile_id uuid;

-- What a suspension touches.
create table if not exists public.user_roles (
  user_id uuid primary key,
  role text not null default 'user'
);
alter table auth.users add column if not exists banned_until timestamptz;
create table if not exists auth.sessions (user_id uuid);

-- Notifications land in a table the cases can read.
create table public.fixture_notifications (
  user_id uuid, title text, body text, route text, kind text, data jsonb
);
create function public.enqueue_app_notification(
  p_user_id uuid, p_title text, p_body text, p_route text, p_kind text, p_data jsonb
) returns void language sql security definer set search_path = public as $$
  insert into public.fixture_notifications values ($1, $2, $3, $4, $5, $6);
$$;

-- As on the server, the moderator check answers yes or no, never "unknown".
create or replace function public.current_user_is_admin() returns boolean
language sql stable as $$
  select coalesce(current_setting('test.admin', true) = 'yes', false)
$$;
alter table public.profiles add column if not exists moderation_comment text;

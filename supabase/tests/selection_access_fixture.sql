-- Disposable local PostgreSQL only. No customer data.
-- Minimal stand-in for the tables and helpers that the selection scripts
-- expect. Table privileges mirror the hosted defaults (everything granted,
-- row level security decides), so the cases exercise the policies.
create extension if not exists pgcrypto;
create schema auth;
create role anon;
create role authenticated;
create role service_role;
create table auth.users(id uuid primary key);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('test.uid', true), '')::uuid
$$;
create function public.current_user_is_admin() returns boolean
language sql stable as $$
  select current_setting('test.admin', true) = 'yes'
$$;
create function public.current_user_can_create_selections() returns boolean
language sql stable as $$
  select current_setting('test.agent', true) = 'yes'
$$;

create table public.profiles(
  id uuid primary key,
  user_id uuid,
  full_name text,
  status text default 'approved'
);
-- Same rule as planned_improvements.sql: an account row is readable by its
-- owner and by admins only. Reproduced by hand, not taken from that file.
create table public.user_profiles(
  user_id uuid primary key,
  full_name text,
  company_name text,
  email text,
  phone text
);
alter table public.user_profiles enable row level security;
create policy "fixture: own account row or admin" on public.user_profiles
  for select to authenticated
  using (user_id = auth.uid() or public.current_user_is_admin());

create table public.selections(
  id uuid primary key default gen_random_uuid(),
  title text not null,
  created_by uuid,
  created_at timestamptz not null default now(),
  client_name text,
  brand_name text,
  budget text,
  location text,
  project_dates text,
  project_roles text,
  request_video_intro boolean not null default false,
  video_intro_requirements text not null default '',
  -- Present before selection_rls_hard_reset.sql on a real project; the
  -- feedback script adds both with "if not exists".
  is_public boolean not null default false,
  status text not null default 'draft'
);
create table public.selection_items(
  selection_id uuid not null references public.selections(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (selection_id, profile_id)
);

-- Objects that external_access_security_hardening.sql touches before it
-- reaches the selection part.
create function public.resolve_auth_email_by_phone(text) returns text
language sql as $$ select null::text $$;
create function public.enqueue_app_notification(
  uuid, text, text, text, text, jsonb
) returns uuid language sql as $$ select null::uuid $$;
create table public.selection_chats(
  id uuid primary key default gen_random_uuid(),
  selection_id uuid,
  created_by uuid
);

-- Subscriptions and blocks, shaped as in feed_mvp.sql.
create table public.follows(
  follower_id uuid not null,
  followee_id uuid not null,
  primary key (follower_id, followee_id)
);
create table public.blocked_users(blocker_user_id uuid, blocked_user_id uuid);
create function public.feed_pair_blocked(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select a is not null and b is not null and a <> b and exists (
    select 1 from public.blocked_users x
    where (x.blocker_user_id = a and x.blocked_user_id = b)
       or (x.blocker_user_id = b and x.blocked_user_id = a)
  );
$$;

grant usage on schema public, auth to anon, authenticated, service_role;
grant all on all tables in schema public to anon, authenticated, service_role;
alter default privileges in schema public
  grant all on tables to anon, authenticated, service_role;

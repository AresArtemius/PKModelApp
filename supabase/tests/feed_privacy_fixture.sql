-- Disposable local PostgreSQL only. No customer data.
create schema auth;
create role anon;
create role authenticated;
create table auth.users(id uuid primary key);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('test.uid',true),'')::uuid
$$;
create function public.current_user_is_admin() returns boolean language sql stable as $$
  select current_setting('test.admin',true) = 'yes'
$$;
create table public.blocked_users(blocker_user_id uuid, blocked_user_id uuid);
create table public.user_profiles(user_id uuid, full_name text, company_name text, city text,
  avatar_url text, account_tag_visibility text, account_tag text, account_type text);
create table public.profiles(id uuid primary key, user_id uuid, status text, full_name text,
  birth_date date, photo_urls text[], cover_photo_url text, city text, active boolean default true);
create function public.profile_billing_is_active(k uuid) returns boolean language sql as $$
  select active from public.profiles where id=k
$$;
create table public.castings(id uuid primary key, created_by uuid, title text, project_stage text,
  is_private boolean default false);
create table public.casting_responses(casting_id uuid, profile_id uuid, user_id uuid, status text);
create table public.notification_preferences(user_id uuid primary key, autopost_enabled boolean default true);
grant usage on schema auth to authenticated,anon;
grant select on public.profiles,public.castings to authenticated;

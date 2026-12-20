-- Disposable local PostgreSQL only. No customer data.
-- Minimal stand-in for what sql/profile_status_guard.sql and
-- sql/profile_badges_guard.sql expect: the profile table with the owner and
-- moderator write rules of profile_submission_moderation_fix.sql, the marks
-- of profile_verification.sql, the role table and the server functions that
-- publish, submit and verify a profile.
-- Run this file, then each of the two guard files twice, then
-- profile_status_guard_cases.sql and profile_badges_guard_cases.sql.
create schema auth;
create role anon;
create role authenticated;
create role service_role;
create table auth.users(id uuid primary key);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('test.uid', true), '')::uuid
$$;

create table public.user_roles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'user'
);
create function public.current_user_is_admin()
returns boolean language sql stable security definer
set search_path = public set row_security = off as $$
  select exists (
    select 1 from public.user_roles
    where user_id::text = auth.uid()::text and lower(role) = 'admin'
  );
$$;
grant execute on function public.current_user_is_admin() to authenticated, anon;
-- The older check that some write rules on the server still use.
create function public.is_admin()
returns boolean language sql stable security definer
set search_path = public set row_security = off as $$
  select exists (
    select 1 from public.user_roles
    where user_id = auth.uid() and lower(role) = 'admin'
  );
$$;
grant execute on function public.is_admin() to authenticated, anon;

create type public.profile_status as enum ('draft', 'pending', 'approved', 'rejected');
create table public.profiles (
  id uuid primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  full_name text not null default '',
  status public.profile_status not null default 'draft',
  moderation_comment text,
  is_pro boolean not null default false,
  pro_until timestamptz,
  is_verified boolean not null default false,
  verification_status text not null default 'none'
    check (verification_status in ('none', 'pending', 'verified', 'rejected')),
  verification_requested_at timestamptz,
  verified_at timestamptz,
  verified_by uuid references auth.users(id) on delete set null
);
alter table public.profiles enable row level security;
create policy "profiles_owner_read_own" on public.profiles
  for select to authenticated using (user_id = auth.uid());
create policy "profiles_admin_read_all" on public.profiles
  for select to authenticated using (public.current_user_is_admin());
create policy "profiles_owner_insert_own" on public.profiles
  for insert to authenticated with check (user_id = auth.uid());
create policy "profiles_owner_update_own" on public.profiles
  for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "profiles_admin_update_all" on public.profiles
  for update to authenticated
  using (public.current_user_is_admin())
  with check (public.current_user_is_admin());
grant select, insert, update on public.profiles to authenticated;
grant all on public.profiles to service_role;
alter table public.profiles force row level security;
alter role service_role bypassrls;

create function public.submit_profile_for_review(p_profile_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  update public.profiles set status = 'pending', moderation_comment = null
  where id = p_profile_id and user_id = auth.uid();
  if not found then
    raise exception 'Profile not found or access denied';
  end if;
end;
$$;
grant execute on function public.submit_profile_for_review(uuid) to authenticated;

create function public.admin_publish_profile(p_profile_id uuid)
returns setof public.profiles language plpgsql security definer
set search_path = public set row_security = off as $$
begin
  if not public.current_user_is_admin() then
    raise exception 'Only admins can publish profiles';
  end if;
  return query
  update public.profiles p set status = 'approved', moderation_comment = null
  where p.id = p_profile_id returning p.*;
end;
$$;
grant execute on function public.admin_publish_profile(uuid) to authenticated;

create function public.admin_set_profile_verification(p_profile_id uuid, p_verified boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.current_user_is_admin() then
    raise exception 'Only admins can verify profiles';
  end if;
  update public.profiles
  set is_verified = coalesce(p_verified, false),
      verification_status = case when coalesce(p_verified, false) then 'verified' else 'rejected' end,
      verified_at = case when coalesce(p_verified, false) then now() else null end,
      verified_by = case when coalesce(p_verified, false) then auth.uid() else null end
  where id = p_profile_id;
  if not found then
    raise exception 'Profile not found';
  end if;
end;
$$;
grant execute on function public.admin_set_profile_verification(uuid, boolean) to authenticated;

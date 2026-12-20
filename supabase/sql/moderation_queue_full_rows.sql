-- The moderation queue returns the whole profile row.
-- When a profile is approved the app writes the section labels of its photos
-- and videos, the cover framing and the showreel, and it takes them from the
-- queue. The queue used to return a fixed list of columns without them, so
-- every approval reset them to defaults. Returning the row itself keeps the
-- queue and the table in step whatever columns are added later.
-- Run after profile_cover_photo_url.sql. Safe to run again.

-- The answer changes its shape, so the function is created anew.
drop function if exists public.pending_profiles_for_moderation();

create function public.pending_profiles_for_moderation()
returns setof public.profiles
language plpgsql
security definer
set search_path = public
set row_security = off
as $$
begin
  if not public.current_user_is_admin() then
    raise exception 'Only admins can view profile moderation';
  end if;

  return query
  select p.*
  from public.profiles p
  where p.status = 'pending'
  order by p.id desc
  limit 200;
end;
$$;

revoke all on function public.pending_profiles_for_moderation() from public;
grant execute on function public.pending_profiles_for_moderation()
  to authenticated;
-- On Supabase a new function is also granted to anon directly, so revoking
-- from public alone leaves the guest able to call it. A plain test database
-- may have no such role.
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on function public.pending_profiles_for_moderation() from anon;
  end if;
end;
$$;

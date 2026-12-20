-- A profile gets into the catalogue only through moderation.
-- Run after profile_submission_moderation_fix.sql. Needs public.is_admin(),
-- as the other files here do. Safe to run again.
--
-- The owner's own write keeps working as before: draft, sent for review, or
-- an already approved profile that stays approved while it is edited. What
-- the owner's write cannot do is turn a profile that is not approved into an
-- approved one; such a write keeps the status the profile had (a new profile
-- goes to review). Moderators and server functions that run with their
-- owner's rights (admin_publish_profile and the like) are not affected.

create or replace function public.guard_profile_status()
returns trigger
language plpgsql
set search_path = public
as $guard_profile_status$
begin
  -- Deliberately not SECURITY DEFINER: current_user must be the role the
  -- write really runs under. Inside a function that runs with its owner's
  -- rights it is that owner, and the function decides for itself.
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  -- Whoever the write rules of this table treat as a moderator.
  if public.current_user_is_admin() or public.is_admin() then
    return new;
  end if;

  if tg_op = 'INSERT' then
    if new.status = 'approved' then
      new.status := 'pending';
    end if;
    return new;
  end if;

  if new.status = 'approved' and old.status is distinct from 'approved' then
    new.status := old.status;
  end if;
  return new;
end;
$guard_profile_status$;

drop trigger if exists profiles_guard_status on public.profiles;
create trigger profiles_guard_status
before insert or update on public.profiles
for each row execute function public.guard_profile_status();

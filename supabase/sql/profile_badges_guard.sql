-- The "verified" mark and the paid mark of a profile are set by moderation
-- and by the server, never by the profile's own write.
-- Run after profile_verification.sql and profile_status_guard.sql. Needs
-- public.is_admin(), as the other files here do. Safe to run again.
--
-- The owner's own write keeps working as before, including the request for
-- verification (status "pending"). What it cannot do is change the marks
-- themselves: such a write keeps the values the profile had, the rest of the
-- write is saved. Moderators and server functions that run with their
-- owner's rights (admin_set_profile_verification and the like) are not
-- affected.

create or replace function public.guard_profile_badges()
returns trigger
language plpgsql
set search_path = public
as $guard_profile_badges$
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
    new.is_verified := false;
    new.verified_at := null;
    new.verified_by := null;
    if new.verification_status is distinct from 'pending' then
      new.verification_status := 'none';
    end if;
    new.is_pro := false;
    new.pro_until := null;
    return new;
  end if;

  new.is_verified := old.is_verified;
  new.verified_at := old.verified_at;
  new.verified_by := old.verified_by;
  -- The one change the owner may make: ask for verification of a profile
  -- that is not verified yet.
  if new.verification_status is distinct from old.verification_status
     and not (new.verification_status = 'pending'
              and old.verification_status is distinct from 'verified') then
    new.verification_status := old.verification_status;
  end if;
  new.is_pro := old.is_pro;
  new.pro_until := old.pro_until;
  return new;
end;
$guard_profile_badges$;

drop trigger if exists profiles_guard_badges on public.profiles;
create trigger profiles_guard_badges
before insert or update on public.profiles
for each row execute function public.guard_profile_badges();

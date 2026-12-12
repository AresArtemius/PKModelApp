-- After casting_project_stages.sql and casting_response_workflow.sql.
-- Run manually after checking existing trigger names and the stage of live castings.
-- Keep RLS in force for the original INSERT. Protect self-submission, not
-- staff invitations or changes of decision on existing responses.
begin;

create or replace function public.guard_casting_submission()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := auth.uid();
begin
  if actor is null or new.status is distinct from 'submitted' then
    return new;
  end if;
  if new.user_id is distinct from actor then
    raise exception 'casting_profile_unavailable' using errcode = '42501';
  end if;

  -- Hold the stage and ownership stable until the caller commits.
  perform 1 from public.castings
    where id = new.casting_id and project_stage = 'accepting_applications'
    for share;
  if not found then
    raise exception 'casting_intake_closed' using errcode = 'P0001';
  end if;
  perform 1 from public.profiles
    where id = new.profile_id and user_id = actor
    for share;
  if not found then
    raise exception 'casting_profile_unavailable' using errcode = '42501';
  end if;
  return new;
end;
$$;

revoke all on function public.guard_casting_submission() from public;
drop trigger if exists casting_submission_guard on public.casting_responses;
create trigger casting_submission_guard
  before insert on public.casting_responses
  for each row execute function public.guard_casting_submission();

commit;

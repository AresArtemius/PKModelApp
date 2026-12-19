-- Selection project details: one way to save them, and client and budget
-- kept inside the project.
--
-- What it changes
--   1. Client name and budget move out of public.selections into
--      public.selection_private_details, readable and writable only by the
--      selection owner and by admins. A published selection row stays readable
--      by link as before, but it no longer carries these two values.
--   2. Brand, location, dates and roles stay in public.selections and stay
--      visible to whoever can open the selection.
--   3. create_selection_project() creates the selection, its items and all
--      project details in one transaction. It calls the installed
--      create_selection_with_items(), so the role check and the plan limits
--      are exactly the ones already in force. A repeated request with the same
--      request id returns the selection created the first time.
--   4. A trigger moves client and budget away from public.selections whenever
--      any client, old app versions included, still writes them there.
--   5. get_selection_manager_contact() gives the manager's personal email and
--      phone to a signed-in viewer of the selection only when the viewer and
--      the manager follow each other. Nobody else gets them from it, a guest
--      cannot call it at all. Access to public.user_profiles is not changed.
--
-- Preconditions (checked below, the script stops if one is missing)
--   selection_rls_hard_reset.sql   -> current_user_owns_selection(uuid)
--   subscriptions_and_limits.sql   -> create_selection_with_items(text, uuid[], boolean, text)
--   marketplace_pipeline_notifications_safety_analytics.sql
--                                  -> selections.client_name, selections.budget
--   feed_mvp.sql                   -> public.follows, feed_pair_blocked(uuid, uuid)
--
-- Order of release: apply this file first, then publish the web app, then the
-- store builds. App versions released before this file keep working: they
-- create selections through create_selection_with_items() as today and simply
-- do not show client and budget.
--
-- Safe to run twice. Nothing is deleted: step 6 moves existing values, it does
-- not drop them. To undo, see selection_project_details_rollback.sql.
--
-- Check after applying (read only):
--   select count(*) from public.selections
--     where coalesce(btrim(client_name), '') <> ''
--        or coalesce(btrim(budget), '') <> '';              -- expected: 0
--   select count(*) from public.selection_private_details;  -- moved rows
--   select has_table_privilege('anon',
--     'public.selection_private_details', 'select');        -- expected: false

do $$
begin
  if to_regprocedure('public.current_user_owns_selection(uuid)') is null then
    raise exception
      'selection_project_details: apply selection_rls_hard_reset.sql first';
  end if;
  if to_regprocedure('public.current_user_is_admin()') is null then
    raise exception
      'selection_project_details: current_user_is_admin() is missing';
  end if;
  if to_regprocedure(
    'public.create_selection_with_items(text, uuid[], boolean, text)'
  ) is null then
    raise exception
      'selection_project_details: apply subscriptions_and_limits.sql first';
  end if;
  if (
    select p.prorettype
    from pg_proc p
    where p.oid = to_regprocedure(
      'public.create_selection_with_items(text, uuid[], boolean, text)'
    )
  ) is distinct from 'uuid'::regtype then
    raise exception
      'selection_project_details: create_selection_with_items() must return uuid';
  end if;
  if not exists (
    select 1
    from information_schema.columns
    where table_schema = 'public'
      and table_name = 'selections'
      and column_name in ('client_name', 'budget')
    having count(*) = 2
  ) then
    raise exception
      'selection_project_details: selections.client_name and budget are missing';
  end if;
  if to_regclass('public.follows') is null
     or to_regprocedure('public.feed_pair_blocked(uuid, uuid)') is null then
    raise exception
      'selection_project_details: apply feed_mvp.sql first';
  end if;
  if to_regprocedure('public.current_user_has_selection_item(uuid)') is null then
    raise exception
      'selection_project_details: current_user_has_selection_item(uuid) is missing';
  end if;
end;
$$;

-- 1. Private part of the project details.
create table if not exists public.selection_private_details (
  selection_id uuid primary key
    references public.selections(id) on delete cascade,
  client_name text not null default '',
  budget text not null default '',
  updated_at timestamptz not null default now()
);

alter table public.selection_private_details enable row level security;

revoke all on table public.selection_private_details from public;
revoke all on table public.selection_private_details from anon;
grant select, insert, update, delete
  on table public.selection_private_details to authenticated;

drop policy if exists "Selection owners and admins read private details"
  on public.selection_private_details;
create policy "Selection owners and admins read private details"
  on public.selection_private_details
  for select
  to authenticated
  using (
    public.current_user_owns_selection(selection_id)
    or public.current_user_is_admin()
  );

drop policy if exists "Selection owners and admins add private details"
  on public.selection_private_details;
create policy "Selection owners and admins add private details"
  on public.selection_private_details
  for insert
  to authenticated
  with check (
    public.current_user_owns_selection(selection_id)
    or public.current_user_is_admin()
  );

drop policy if exists "Selection owners and admins change private details"
  on public.selection_private_details;
create policy "Selection owners and admins change private details"
  on public.selection_private_details
  for update
  to authenticated
  using (
    public.current_user_owns_selection(selection_id)
    or public.current_user_is_admin()
  )
  with check (
    public.current_user_owns_selection(selection_id)
    or public.current_user_is_admin()
  );

drop policy if exists "Selection owners and admins remove private details"
  on public.selection_private_details;
create policy "Selection owners and admins remove private details"
  on public.selection_private_details
  for delete
  to authenticated
  using (
    public.current_user_owns_selection(selection_id)
    or public.current_user_is_admin()
  );

-- 2. One request, one selection.
alter table public.selections
  add column if not exists client_request_id uuid;

create unique index if not exists selections_owner_request_key
  on public.selections (created_by, client_request_id)
  where client_request_id is not null;

-- 3. Whatever still writes client or budget into the shared row, the values
--    end up in the private table and the shared row is cleared in the same
--    statement, so no other session ever sees them there.
create or replace function public.move_selection_private_details()
returns trigger
language plpgsql
security definer
set search_path = public
set row_security = off
as $$
declare
  v_client text := btrim(coalesce(new.client_name, ''));
  v_budget text := btrim(coalesce(new.budget, ''));
begin
  if v_client = '' and v_budget = '' then
    return null;
  end if;

  insert into public.selection_private_details as d (
    selection_id,
    client_name,
    budget
  )
  values (new.id, v_client, v_budget)
  on conflict (selection_id) do update set
    client_name = case
      when excluded.client_name <> '' then excluded.client_name
      else d.client_name
    end,
    budget = case
      when excluded.budget <> '' then excluded.budget
      else d.budget
    end,
    updated_at = now();

  update public.selections
  set client_name = null,
      budget = null
  where id = new.id;

  return null;
end;
$$;

revoke all on function public.move_selection_private_details() from public;

drop trigger if exists move_selection_private_details on public.selections;
create trigger move_selection_private_details
after insert or update of client_name, budget on public.selections
for each row
execute function public.move_selection_private_details();

-- 4. The one way to create a selection with its project details.
create or replace function public.create_selection_project(
  p_title text,
  p_profile_ids uuid[],
  p_request_video_intro boolean default false,
  p_video_intro_requirements text default '',
  p_brand_name text default '',
  p_location text default '',
  p_project_dates text default '',
  p_project_roles text default '',
  p_client_name text default '',
  p_budget text default '',
  p_request_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_selection_id uuid;
  v_client text := btrim(coalesce(p_client_name, ''));
  v_budget text := btrim(coalesce(p_budget, ''));
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  if p_request_id is not null then
    -- Two copies of the same request wait for each other here.
    perform pg_advisory_xact_lock(
      hashtextextended(v_user_id::text || ':' || p_request_id::text, 0)
    );

    select s.id
    into v_selection_id
    from public.selections s
    where s.created_by = v_user_id
      and s.client_request_id = p_request_id;

    if found then
      return v_selection_id;
    end if;
  end if;

  -- Role check, plan limits, the selection row and its items: the installed
  -- function decides, nothing is repeated or relaxed here.
  v_selection_id := public.create_selection_with_items(
    p_title,
    p_profile_ids,
    p_request_video_intro,
    p_video_intro_requirements
  );

  update public.selections
  set brand_name = nullif(btrim(coalesce(p_brand_name, '')), ''),
      location = nullif(btrim(coalesce(p_location, '')), ''),
      project_dates = nullif(btrim(coalesce(p_project_dates, '')), ''),
      project_roles = nullif(btrim(coalesce(p_project_roles, '')), ''),
      client_request_id = p_request_id
  where id = v_selection_id;

  if v_client <> '' or v_budget <> '' then
    insert into public.selection_private_details (
      selection_id,
      client_name,
      budget
    )
    values (v_selection_id, v_client, v_budget)
    on conflict (selection_id) do update set
      client_name = excluded.client_name,
      budget = excluded.budget,
      updated_at = now();
  end if;

  return v_selection_id;
end;
$$;

revoke all on function public.create_selection_project(
  text, uuid[], boolean, text, text, text, text, text, text, text, uuid
) from public;
revoke all on function public.create_selection_project(
  text, uuid[], boolean, text, text, text, text, text, text, text, uuid
) from anon;
grant execute on function public.create_selection_project(
  text, uuid[], boolean, text, text, text, text, text, text, text, uuid
) to authenticated;

-- 5. Personal contacts of the manager for the page of a selection. They are
--    shared only with a signed-in viewer who can open the selection, whom
--    the manager follows and who follows the manager, and never across a
--    block. Everyone else gets no row.
create or replace function public.get_selection_manager_contact(
  p_selection_id uuid
)
returns table (
  email text,
  phone text
)
language sql
stable
security definer
set search_path = public
set row_security = off
as $$
  select
    coalesce(up.email, ''),
    coalesce(up.phone, '')
  from public.selections s
  join public.user_profiles up
    on up.user_id = s.created_by
  where s.id = p_selection_id
    and auth.uid() is not null
    and auth.uid() <> s.created_by
    and (
      coalesce(s.is_public, false)
      or public.current_user_has_selection_item(s.id)
    )
    and exists (
      select 1
      from public.follows f
      where f.follower_id = auth.uid()
        and f.followee_id = s.created_by
    )
    and exists (
      select 1
      from public.follows f
      where f.follower_id = s.created_by
        and f.followee_id = auth.uid()
    )
    and not public.feed_pair_blocked(auth.uid(), s.created_by);
$$;

revoke all on function public.get_selection_manager_contact(uuid) from public;
revoke all on function public.get_selection_manager_contact(uuid) from anon;
grant execute on function public.get_selection_manager_contact(uuid)
  to authenticated;

-- 6. Existing selections: move what is already stored. The trigger from
--    step 3 does the move; this statement only touches the rows that still
--    hold a value, and changes nothing when run again.
update public.selections
set client_name = client_name,
    budget = budget
where coalesce(btrim(client_name), '') <> ''
   or coalesce(btrim(budget), '') <> '';

notify pgrst, 'reload schema';

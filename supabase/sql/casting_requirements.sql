-- Manual migration for 1.1.2. Requires casting_project_stages, casting_response_workflow,
-- profile_birth_date, account_public_roles. RLS stays in force. See docs/casting_requirements.md.
begin;

-- Remember whether this run introduces the schema: only then can a casting
-- that is taking responses be left without reviewed requirements by accident.
do $$
begin
  perform set_config('pk.requirements_first_run', (not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'castings'
      and column_name = 'casting_requirements'))::text, true);
end;
$$;

alter table public.castings
  add column if not exists casting_requirements jsonb,
  add column if not exists requirements_version uuid not null default gen_random_uuid();
alter table public.casting_responses
  add column if not exists casting_role text,
  add column if not exists requirements_version uuid;

-- NULL means an old brief not reviewed yet. [] means explicitly unrestricted.
-- NULL only remains on castings that existed before this schema.
create or replace function public.validate_casting_requirements()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  item jsonb;
  rule jsonb;
  n jsonb;
  bounds jsonb;
  names text[] := '{}';
  fields text[];
  k text;
  lo int;
  hi int;
begin
  if auth.uid() is not null and public.current_user_is_admin() is not true then
    raise exception 'casting_admin_required' using errcode = '42501';
  end if;
  -- An app released before this schema sends no requirements. Its castings
  -- were always unrestricted, so store that instead of refusing the insert.
  if tg_op = 'INSERT' and new.casting_requirements is null then
    new.casting_requirements := '[]'::jsonb;
  end if;
  if jsonb_typeof(new.casting_requirements) is distinct from 'array'
     or jsonb_array_length(new.casting_requirements) > 12 then
    raise exception 'invalid_casting_requirements';
  end if;
  for item in select value from jsonb_array_elements(new.casting_requirements) loop
    if jsonb_typeof(item->'name') is distinct from 'string'
      or item - 'name' - 'rules' <> '{}'::jsonb
      or length(item->>'name') not between 1 and 64
      or (item->>'name') ~ '(^[[:space:]]|[[:space:]]$|[[:cntrl:]])'
      or lower(item->>'name') = any(names)
      or jsonb_typeof(item->'rules') is distinct from 'array'
      or jsonb_array_length(item->'rules') not between 1 and 6 then
      raise exception 'invalid_casting_role';
    end if;
    names := array_append(names, lower(item->>'name'));
    fields := '{}';
    for rule in select value from jsonb_array_elements(item->'rules') loop
      k := rule->>'field';
      case k
        when 'height' then lo := 30; hi := 220;
        when 'bust','waist','hips' then lo := 10; hi := 200;
        when 'shoe_size' then lo := 1; hi := 70;
        when 'age' then lo := 0; hi := 99;
        else raise exception 'invalid_casting_field';
      end case;
      if k = any(fields) or not (rule ?& array['min','max','values','preferred'])
        or rule - array['field','min','max','values','preferred'] <> '{}'::jsonb
        or jsonb_typeof(rule->'preferred') is distinct from 'boolean'
        or jsonb_typeof(rule->'values') is distinct from 'array' then
        raise exception 'invalid_casting_rule';
      end if;
      fields := array_append(fields,k);
      bounds := jsonb_strip_nulls(jsonb_build_object('min',rule->'min','max',rule->'max'));
      if jsonb_array_length(rule->'values') > 0 then
        if bounds <> '{}'::jsonb or jsonb_array_length(rule->'values') > 20
           or (select count(distinct value) from jsonb_array_elements(rule->'values'))
               <> jsonb_array_length(rule->'values') then
          raise exception 'invalid_casting_values';
        end if;
      elsif bounds = '{}'::jsonb or (rule->>'min')::int > (rule->>'max')::int then
        raise exception 'invalid_casting_range';
      end if;
      for n in select value from jsonb_array_elements(rule->'values')
               union all select value from jsonb_each(bounds) loop
        if jsonb_typeof(n) <> 'number' or n::text !~ '^[0-9]{1,3}$'
           or n::text::int not between lo and hi then
          raise exception 'invalid_casting_value';
        end if;
      end loop;
    end loop;
  end loop;
  new.requirements_version := gen_random_uuid();
  return new;
end;
$$;
revoke all on function public.validate_casting_requirements() from public;
drop trigger if exists validate_casting_requirements on public.castings;
create trigger validate_casting_requirements before insert or update of casting_requirements, requirements_version
  on public.castings for each row execute function public.validate_casting_requirements();

create or replace function public.set_casting_requirements(
  p_casting_id uuid, p_version uuid, p_roles jsonb
) returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or public.current_user_is_admin() is not true then
    raise exception 'casting_admin_required' using errcode = '42501';
  end if;
  update public.castings set casting_requirements = p_roles
    where id = p_casting_id and requirements_version = p_version;
  if not found then raise exception 'casting_requirements_changed'; end if;
end;
$$;
revoke all on function public.set_casting_requirements(uuid,uuid,jsonb) from public;
grant execute on function public.set_casting_requirements(uuid,uuid,jsonb) to authenticated;
-- On Supabase a new function is also granted to anon directly, so revoking
-- from public alone leaves the guest able to call it. A plain test database
-- may have no such role.
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on function public.set_casting_requirements(uuid,uuid,jsonb) from anon;
  end if;
end;
$$;

-- One trigger per row, one transaction per PostgREST bulk request.
-- Do not infer access from the caller-provided status, user or measurements.
create or replace function public.enforce_casting_requirements()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  criteria jsonb;
  revision uuid;
  role_rules jsonb;
  rule jsonb;
  p record;
  actual int;
  today date := (statement_timestamp() at time zone 'UTC')::date;
begin
  if tg_op = 'UPDATE' then
    if (new.casting_id,new.profile_id,new.user_id,new.casting_role,new.requirements_version)
        is distinct from (old.casting_id,old.profile_id,old.user_id,old.casting_role,old.requirements_version) then
      raise exception 'casting_response_identity_locked';
    end if;
    if new.status is distinct from old.status and actor is not null
       and public.current_user_is_admin() is not true
       and not (new.status = 'invited' and actor <> new.user_id
         and public.current_user_can_create_selections() is true) then
      raise exception 'casting_status_forbidden' using errcode = '42501';
    end if;
    return new;
  end if;
  if actor is null then raise exception 'casting_auth_required' using errcode = '42501'; end if;
  if new.status = 'invited' and actor <> new.user_id and public.current_user_can_create_selections() is true then
    perform 1 from public.profiles where id = new.profile_id and user_id = new.user_id for share;
    if not found then raise exception 'casting_profile_unavailable'; end if;
    return new;
  end if;
  if new.user_id is distinct from actor or new.status is distinct from 'submitted' then
    raise exception 'casting_profile_unavailable' using errcode = '42501';
  end if;

  select casting_requirements, requirements_version into criteria, revision
    from public.castings where id = new.casting_id and project_stage = 'accepting_applications' for share;
  if not found then raise exception 'casting_intake_closed'; end if;
  select height,bust,waist,hips,shoe_size,birth_date into p
    from public.profiles where id = new.profile_id and user_id = actor for share;
  if not found then raise exception 'casting_profile_unavailable' using errcode = '42501'; end if;
  if criteria is null or (new.requirements_version is distinct from revision and
      (new.requirements_version is not null or criteria <> '[]'::jsonb)) then
    raise exception 'casting_requirements_changed';
  end if;
  if criteria = '[]'::jsonb then
    if new.casting_role is not null then raise exception 'casting_requirements_changed'; end if;
    return new; -- Old clients: only explicitly unrestricted projects.
  end if;
  select value->'rules' into role_rules from jsonb_array_elements(criteria)
    where value->>'name' = new.casting_role;
  if role_rules is null then raise exception 'casting_requirements_not_met'; end if;

  for rule in select value from jsonb_array_elements(role_rules) loop
    if (rule->>'preferred')::boolean then continue; end if;
    actual := case rule->>'field'
      when 'height' then p.height when 'bust' then p.bust
      when 'waist' then p.waist when 'hips' then p.hips
      when 'shoe_size' then p.shoe_size
      when 'age' then case when p.birth_date <= today
        then extract(year from age(today::timestamp,p.birth_date::timestamp))::int end
    end;
    if actual is null or actual not between
         (case rule->>'field' when 'age' then 0 when 'height' then 30 when 'shoe_size' then 1 else 10 end)
         and (case rule->>'field' when 'age' then 99 when 'height' then 220 when 'shoe_size' then 70 else 200 end)
       or actual < (rule->>'min')::int or actual > (rule->>'max')::int
       or (jsonb_array_length(rule->'values') > 0 and not (rule->'values' @> to_jsonb(actual))) then
      raise exception 'casting_requirements_not_met';
    end if;
  end loop;
  return new;
end;
$$;
revoke all on function public.enforce_casting_requirements() from public;
-- Replaces casting_response_intake.sql; a distinct name keeps this guard in effect if legacy SQL runs later.
drop trigger if exists casting_submission_guard on public.casting_responses;
drop trigger if exists enforce_casting_requirements on public.casting_responses;
create trigger enforce_casting_requirements before insert or update on public.casting_responses
  for each row execute function public.enforce_casting_requirements();

-- Transition, first run only. A casting that accepts responses must leave this
-- transaction with reviewed requirements: NULL would stop its responses at
-- COMMIT. Put the agreed updates here, one per casting. '[]' is the only value
-- an app without this schema can still answer.
--   update public.castings set casting_requirements = '[]'::jsonb where id = '<uuid>';
do $$
begin
  if current_setting('pk.requirements_first_run', true) = 'true' and exists (
       select 1 from public.castings
       where project_stage = 'accepting_applications' and casting_requirements is null) then
    raise exception 'open_castings_need_requirements' using hint =
      'Set casting_requirements for every casting that accepts responses, inside this transaction. See docs/casting_requirements.md.';
  end if;
end;
$$;

commit;

-- PK Management 1.2.0. Apply after casting_project_stages, casting_reference_media,
-- casting_extra_info and casting_requirements. No table changes or data backfill.
begin;

-- Do not install the writer without the existing role validator.
do $$
begin
  if not exists (
    select 1 from pg_catalog.pg_trigger
    where tgrelid = 'public.castings'::regclass
      and tgname = 'validate_casting_requirements'
      and tgfoid = 'public.validate_casting_requirements()'::regprocedure
      and tgenabled in ('O', 'A')
  ) then
    raise exception 'casting_requirements_schema_required';
  end if;
end;
$$;

create or replace function public.admin_get_casting_for_edit(p_casting_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  c public.castings%rowtype;
begin
  if auth.uid() is null or public.current_user_is_admin() is not true then
    raise exception 'casting_admin_required' using errcode = '42501';
  end if;
  select * into c from public.castings where id = p_casting_id;
  if not found then raise exception 'casting_not_found'; end if;
  return jsonb_build_object(
    'id', c.id, 'title', c.title, 'description', c.description,
    'extra_info', c.extra_info, 'fee', c.fee, 'rights', c.rights,
    'dates', c.dates, 'reference_media', c.reference_media,
    'project_stage', c.project_stage, 'casting_requirements', c.casting_requirements,
    'requirements_version', c.requirements_version,
    'edit_version', md5(to_jsonb(c)::text)
  );
end;
$$;

create or replace function public.admin_update_casting(
  p_casting_id uuid, p_edit_version text, p_changes jsonb
) returns void language plpgsql security definer set search_path = '' as $$
declare
  original public.castings%rowtype;
  edited public.castings%rowtype;
  k text;
begin
  if auth.uid() is null or public.current_user_is_admin() is not true then
    raise exception 'casting_admin_required' using errcode = '42501';
  end if;
  select * into original from public.castings where id = p_casting_id for update;
  if not found then raise exception 'casting_not_found'; end if;
  if md5(to_jsonb(original)::text) is distinct from p_edit_version then
    raise exception 'casting_edit_conflict';
  end if;
  if jsonb_typeof(p_changes) is distinct from 'object' or p_changes = '{}'::jsonb
     or p_changes - array['title','description','extra_info','fee','rights',
       'dates','reference_media','project_stage','casting_requirements'] <> '{}'::jsonb then
    raise exception 'invalid_casting_changes';
  end if;
  for k in select jsonb_object_keys(p_changes) loop
    if jsonb_typeof(p_changes->k) <> (case
      when k in ('dates','reference_media','casting_requirements') then 'array'
      else 'string' end) then
      raise exception 'invalid_casting_changes';
    end if;
  end loop;
  if p_changes ? 'dates' and exists (
    select 1 from jsonb_array_elements(p_changes->'dates') d
    where jsonb_typeof(d) <> 'string' or d #>> '{}' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}(T00:00:00[.]000)?$'
      or left(d #>> '{}',10)::date is null
  ) then raise exception 'invalid_casting_dates'; end if;
  if p_changes ? 'reference_media' and exists (
    select 1 from jsonb_array_elements(p_changes->'reference_media') m
    where jsonb_typeof(m->'url') is distinct from 'string' or btrim(m->>'url') = ''
  ) then raise exception 'invalid_casting_media'; end if;

  -- Use the actual column types, including date[]/text[]/jsonb on different installations.
  edited := jsonb_populate_record(original, p_changes);
  if coalesce(edited.title, '') !~ '[^[:space:]]' or edited.casting_requirements is null
     or (p_changes ?| array['description','extra_info'] and not (p_changes ? 'casting_requirements'))
     or edited.project_stage not in ('intake','accepting_applications','shortlist',
       'callback','approval','shoot','completed') then
    raise exception 'invalid_casting_changes';
  end if;

  -- The existing UPDATE OF trigger validates conditions and rotates their
  -- version. Do not invalidate applications in progress for a fee-only edit.
  if edited.casting_requirements is distinct from original.casting_requirements then
    update public.castings set
      title = edited.title, description = edited.description, extra_info = edited.extra_info,
      fee = edited.fee, rights = edited.rights, dates = edited.dates,
      project_stage = edited.project_stage, reference_media = edited.reference_media,
      casting_requirements = edited.casting_requirements
    where id = p_casting_id;
  else
    update public.castings set
      title = edited.title, description = edited.description, extra_info = edited.extra_info,
      fee = edited.fee, rights = edited.rights, dates = edited.dates,
      project_stage = edited.project_stage, reference_media = edited.reference_media
    where id = p_casting_id;
  end if;
end;
$$;

revoke all on function public.admin_get_casting_for_edit(uuid) from public;
revoke all on function public.admin_update_casting(uuid,text,jsonb) from public;
grant execute on function public.admin_get_casting_for_edit(uuid) to authenticated;
grant execute on function public.admin_update_casting(uuid,text,jsonb) to authenticated;
-- On Supabase a new function is also granted to anon directly, so revoking
-- from public alone leaves the guest able to call it. A plain test database
-- may have no such role.
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on function public.admin_get_casting_for_edit(uuid) from anon;
    revoke all on function public.admin_update_casting(uuid,text,jsonb) from anon;
  end if;
end;
$$;

commit;

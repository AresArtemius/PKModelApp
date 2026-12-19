-- Disposable DB only: casting_requirements_fixture.sql, casting_requirements.sql,
-- casting_editor.sql twice, then this file. No production data.
begin;
alter table public.castings add column title text, add column description text,
  add column extra_info text, add column rights text, add column fee text,
  add column dates text[], add column reference_media jsonb default '[]',
  add column created_at timestamptz default now();
set local test.staff = 'yes';
do $$
declare
  cid uuid;
  snapshot jsonb;
  old_version uuid;
  media jsonb := '[{"url":"https://example.invalid/a","kind":"image","credit":"PK"}]';
  roles jsonb := '[{"name":"Main","rules":[{"field":"age","min":18,"max":null,"preferred":false,"values":[]}]}]';
  change jsonb;
  response jsonb;
begin
  insert into public.castings(title, project_stage, casting_requirements)
    values ('Before','accepting_applications','[]') returning id, requirements_version into cid, old_version;
  insert into public.casting_responses(casting_id,profile_id,requirements_version)
    values (cid,1,old_version) returning to_jsonb(casting_responses) into response;
  snapshot := public.admin_get_casting_for_edit(cid);
  perform set_config('test.staff','no',true);
  begin
    perform public.admin_get_casting_for_edit(cid);
    raise exception 'non-admin read';
  exception when insufficient_privilege then null; end;
  begin
    perform public.admin_update_casting(cid,snapshot->>'edit_version','{"fee":"free"}');
    raise exception 'non-admin write';
  exception when insufficient_privilege then null; end;
  perform set_config('test.staff','yes',true);
  perform public.admin_update_casting(cid,snapshot->>'edit_version','{"fee":"25000"}');
  if (select requirements_version from public.castings where id=cid) <> old_version then
    raise exception 'fee edit invalidated pending applications'; end if;
  begin
    perform public.admin_update_casting(cid,snapshot->>'edit_version','{"title":"Stale"}');
    raise exception 'accepted stale write';
  exception when others then if sqlerrm <> 'casting_edit_conflict' then raise; end if; end;
  snapshot := public.admin_get_casting_for_edit(cid);
  foreach change in array array['{"title":"   "}'::jsonb,'{"created_at":"2000-01-01"}',
     '{"description":"unconfirmed"}','{"dates":["bad"]}','{"project_stage":"oops"}',
     '{"title":"Bad","casting_requirements":[{}]}','{"reference_media":[{}]}'] loop
    begin
      perform public.admin_update_casting(cid,snapshot->>'edit_version',change);
      raise exception 'accepted invalid input';
    exception when others then if sqlerrm not like 'invalid%casting%' then raise; end if; end;
    if snapshot <> public.admin_get_casting_for_edit(cid) then raise exception 'partial write'; end if;
  end loop;
  change := jsonb_build_object('description','Studio','title','After','extra_info','Moscow',
    'fee','30 000 ₽','rights','1 year','project_stage','shoot','casting_requirements',roles,
    'reference_media',media,'dates',jsonb_build_array('2027-01-21T00:00:00.000','2027-02-02'));
  perform public.admin_update_casting(cid,snapshot->>'edit_version',change);
  snapshot := public.admin_get_casting_for_edit(cid);
  if not (snapshot @> change) or (snapshot->>'requirements_version')::uuid = old_version
     or not exists (select 1 from public.casting_responses r where to_jsonb(r)=response)
     or (select count(*) from public.castings) <> 2 then
    raise exception 'published edit did not preserve the casting or application';
  end if;
end;
$$;
rollback;

create function pg_temp.must_fail(stmt text, msg text) returns void language plpgsql as $$
begin
  begin
    execute stmt;
  exception when others then
    if sqlerrm = msg then return; end if;
    raise;
  end;
  raise exception 'Unexpected success: %', stmt;
end;
$$;
create view active_test as select id, requirements_version as rev from public.castings;
create function pg_temp.apply_for(ids int[], role_name text default 'A') returns void language sql as $$
  insert into public.casting_responses(casting_id,profile_id,casting_role,requirements_version)
    select id,i,role_name,rev from active_test cross join unnest(ids) i
$$;
select pg_temp.must_fail('select pg_temp.apply_for(array[1])','casting_intake_closed');
-- Reopened without a review: still closed for responses.
update public.castings set project_stage = 'accepting_applications';
select pg_temp.must_fail('select pg_temp.apply_for(array[1])','casting_requirements_changed');
select pg_temp.must_fail('update castings set casting_requirements = ''[]''','casting_admin_required');
set test.staff='yes';
select pg_temp.must_fail('update castings set casting_requirements = ''[{}]''','invalid_casting_role');
update public.castings set casting_requirements = '[
  {"name":"A","rules":[
    {"field":"height","min":170,"max":175,"values":[],"preferred":false},
    {"field":"shoe_size","min":null,"max":null,"values":[38,40],"preferred":false},
    {"field":"waist","min":50,"max":60,"values":[],"preferred":true}]},
  {"name":"B","rules":[
    {"field":"height","min":null,"max":169,"values":[],"preferred":false},
    {"field":"shoe_size","min":39,"max":39,"values":[],"preferred":false}]}
]';
set test.staff='no';

select pg_temp.must_fail('select pg_temp.apply_for(array[1,3])','casting_requirements_not_met');
select pg_temp.must_fail('select pg_temp.apply_for(array[4])','casting_requirements_not_met');
select pg_temp.must_fail('select pg_temp.apply_for(array[5])','casting_requirements_not_met');
select pg_temp.must_fail('select pg_temp.apply_for(array[6])','casting_requirements_not_met');
select pg_temp.must_fail('select pg_temp.apply_for(array[7])','casting_requirements_not_met');
select pg_temp.must_fail('select pg_temp.apply_for(array[7],''B'')','casting_requirements_not_met');
select pg_temp.must_fail('select pg_temp.apply_for(array[8],''C'')','casting_requirements_not_met');
select pg_temp.must_fail('select pg_temp.apply_for(array[10])','casting_profile_unavailable');
select pg_temp.must_fail('insert into casting_responses select id,8,auth.uid(),''invited'' from active_test','casting_profile_unavailable');
select pg_temp.must_fail('insert into casting_responses select id,8 from active_test','casting_requirements_changed');
select pg_temp.must_fail('insert into casting_responses select id,8,auth.uid(),''submitted'',''A'',gen_random_uuid() from active_test','casting_requirements_changed');
select pg_temp.apply_for(array[1,2]);
select pg_temp.apply_for(array[9],'B');
select pg_temp.must_fail('update casting_responses set profile_id=3 where profile_id=1','casting_response_identity_locked');
set test.staff='yes';
update casting_responses set status='callback' where profile_id=1;
insert into casting_responses select id,10,'00000000-0000-0000-0000-000000000002','invited' from active_test;
select pg_temp.must_fail('select set_casting_requirements(id,gen_random_uuid(),''[]'') from active_test','casting_requirements_changed');
select set_casting_requirements(id,rev,'[{"name":"Age","rules":[
  {"field":"age","min":0,"max":0,"values":[],"preferred":false}
]}]') from active_test;
set test.staff='no';
select pg_temp.must_fail('select pg_temp.apply_for(array[3],''Age'')','casting_requirements_not_met');
update profiles set birth_date=(statement_timestamp() at time zone 'UTC')::date where id=3;
select pg_temp.apply_for(array[3],'Age');
update profiles set birth_date=(statement_timestamp() at time zone 'UTC')::date - 370 where id=4;
select pg_temp.must_fail('select pg_temp.apply_for(array[4],''Age'')','casting_requirements_not_met');
set test.staff='yes';
select set_casting_requirements(id,rev,'[]') from active_test;
set test.staff='no';
insert into casting_responses select id,8 from active_test;
update castings set project_stage='completed';
select pg_temp.must_fail('select pg_temp.apply_for(array[3],null)','casting_intake_closed');
do $$begin
  if (select count(*) from casting_responses) <> 6 or
      not exists(select 1 from casting_responses where profile_id=1 and status='callback' and casting_role='A')
    then raise exception 'Unexpected responses'; end if;
end$$;

-- An app released before this schema creates a casting without requirements
-- and answers it without a version. Only an administrator can create one.
select pg_temp.must_fail('insert into castings(project_stage) values (''accepting_applications'')','casting_admin_required');
set test.staff='yes';
insert into castings(id,project_stage)
  values ('00000000-0000-0000-0000-0000000000aa','accepting_applications');
set test.staff='no';
insert into casting_responses(casting_id,profile_id)
  values ('00000000-0000-0000-0000-0000000000aa',1);
do $$begin
  if (select casting_requirements from castings
      where id = '00000000-0000-0000-0000-0000000000aa') is distinct from '[]'::jsonb
    then raise exception 'A casting from an old app must be unrestricted'; end if;
end$$;

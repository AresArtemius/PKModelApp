-- Disposable DB only: fixture, profile_analytics_breakdown.sql twice, then this file.
do $$
declare
  owner_id uuid := gen_random_uuid();
  other_id uuid := gen_random_uuid();
  a uuid := gen_random_uuid();
  b uuid := gen_random_uuid();
  c uuid := gen_random_uuid();
  d uuid := gen_random_uuid();
  result jsonb;
  rows jsonb;
begin
  insert into public.profiles values
    (a,owner_id,' Anna '),(b,owner_id,'Boris'),(c,owner_id,null),(d,other_id,'Other');
  insert into public.profile_analytics_events values
    (a,'profile_view','2026-01-01'),(a,'profile_view','2026-01-02'),
    (a,'invitation','2026-02-15'),(b,'selection_add','2026-01-03'),
    (d,'profile_view','2026-12-01');
  insert into public.selection_items values (a,null),(a,null),(a,now()),(b,null),(d,null);
  insert into public.selection_chats values (a),(a),(a),(d);
  assert not has_function_privilege('anon','public.get_my_profile_analytics_breakdown()','execute');
  set local role authenticated;
  result := public.get_my_profile_analytics_breakdown();
  assert result->'profiles' = '[]'::jsonb;
  perform set_config('test.uid',owner_id::text,true);
  result := public.get_my_profile_analytics_breakdown();
  rows := result->'profiles';
  assert (result->>'last_event_at')::timestamptz = '2026-02-15'::timestamptz;
  assert jsonb_array_length(rows) = 3;
  assert rows->0 = jsonb_build_object('id',c,'name','','views',0,'selection_adds',0,'chats',0);
  assert rows->1 = jsonb_build_object('id',a,'name','Anna','views',2,'selection_adds',2,'chats',3);
  assert rows->2 = jsonb_build_object('id',b,'name','Boris','views',0,'selection_adds',1,'chats',0);
  perform set_config('test.uid',other_id::text,true);
  rows := public.get_my_profile_analytics_breakdown()->'profiles';
  assert jsonb_array_length(rows) = 1 and rows->0->>'id' = d::text;
  perform set_config('test.uid',gen_random_uuid()::text,true);
  assert public.get_my_profile_analytics_breakdown() =
    '{"profiles":[],"last_event_at":null}'::jsonb;
  reset role;
end $$;

-- Run after feed_privacy_fixture, feed_mvp, feed_reposts, feed_post_page, feed_delete_post and feed_autoposts twice.
grant select,insert,update on public.posts,public.post_media to authenticated;
grant select on public.post_likes,public.post_saves to authenticated;

do $$
declare
  parent uuid := gen_random_uuid();
  owner uuid := gen_random_uuid();
  stranger uuid := gen_random_uuid();
  child uuid := gen_random_uuid();
  unknown_id uuid := gen_random_uuid();
  adult uuid := gen_random_uuid();
  project uuid := gen_random_uuid();
  media_post uuid;
  news_post uuid;
  rows_count int;
  info jsonb;
begin
  insert into auth.users values (parent),(owner),(stranger);
  insert into notification_preferences values (parent,true),(owner,false);
  insert into profiles(id,user_id,status,full_name,birth_date) values
    (child,parent,'approved','Аня',current_date - interval '12 years'),
    (unknown_id,parent,'approved','Без даты',null),
    (adult,stranger,'approved','Антон',current_date - interval '18 years');
  update profiles set photo_urls = array['one','two'];
  insert into castings values (project,owner,'Лето','intake',false);
  update castings set project_stage = 'accepting_applications';
  insert into casting_responses values (project,child,parent,'submitted');
  update casting_responses set status = 'approved';
  assert not exists(select 1 from posts), 'no automatic posts for any legacy setting';
  assert not (select autopost_enabled from notification_preferences where user_id=owner);
  perform set_config('test.uid',parent::text,true);
  set local role authenticated;
  info := feed_my_publications();
  assert jsonb_array_length(info->'profiles') = 2 and info->'projects' = '[]';
  assert info#>'{profiles,0,bookings}' = '[]' and info#>'{profiles,0,photos}' = '["one","two"]';
  assert info#>'{profiles,1,photos}' = '[]';
  begin
    perform feed_publish_reviewed(child,'Аня',true,true,true,null,project,'Лето');
    raise exception 'expected refusal without owner consent';
  exception when others then assert sqlerrm = 'approval unavailable'; end;
  begin
    perform feed_set_disclosure(project,'Лето',true);
    raise exception 'expected wrong owner';
  exception when others then assert sqlerrm = 'project unavailable'; end;
  begin
    perform feed_publish_reviewed(child,'Аня',true,true,false,'one',null,null);
    raise exception 'expected representative required';
  exception when others then assert sqlerrm = 'missing confirmation or target'; end;
  begin
    perform feed_publish_reviewed(unknown_id,'Без даты',false,true,true,'one',null,null);
    raise exception 'expected missing age';
  exception when others then assert sqlerrm = 'profile unavailable'; end;
  begin
    perform feed_publish_reviewed(child,'Аня',false,true,true,'one',null,null);
    raise exception 'expected wrong age';
  exception when others then assert sqlerrm = 'profile unavailable'; end;
  begin
    perform feed_publish_reviewed(adult,'Антон',false,true,true,'one',null,null);
    raise exception 'expected wrong account';
  exception when others then assert sqlerrm = 'profile unavailable'; end;
  begin
    perform feed_publish_reviewed(child,'Аня',true,true,true,'unapproved',null,null);
    raise exception 'expected invalid photo';
  exception when others then assert sqlerrm = 'photo unavailable'; end;
  media_post := feed_publish_reviewed(child,'Аня',true,true,true,'one',null,null);
  begin
    perform feed_publish_reviewed(child,'Аня',true,true,true,'one',null,null);
    raise exception 'expected duplicate';
  exception when unique_violation then null; end;
  assert (select count(*)=1 from posts);
  assert exists(select 1 from posts where id=media_post and not auto and not comments_enabled
     and city='' and profile_id is null and body='');
  assert (select count(*)=1 from post_media where url='one');
  reset role;
  update profiles set photo_urls = array['one','two','three'] where id=child;
  assert (select count(*)=1 from post_media);
  assert (feed_my_publications()#>'{profiles,0,photos}') = '["two","three"]';
  perform set_config('test.uid',owner::text,true);
  perform feed_set_disclosure(project,'Лето',true);
  perform set_config('test.uid',parent::text,true);
  assert feed_my_publications()#>>'{profiles,0,bookings,0,title}' = 'Лето';
  perform set_config('test.uid',owner::text,true);
  perform feed_set_disclosure(project,'Лето',false);
  perform set_config('test.uid',parent::text,true);
  begin
    perform feed_publish_reviewed(child,'Аня',true,true,true,null,project,'Лето');
    raise exception 'expected revocation';
  exception when others then assert sqlerrm = 'approval unavailable'; end;
  perform set_config('test.uid',owner::text,true);
  perform feed_set_disclosure(project,'Лето',true);
  update castings set is_private=true;
  assert not exists(select 1 from feed_project_disclosures);
  update castings set is_private=null;
  assert feed_my_publications()->'projects' = '[]', 'unknown project visibility';
  update castings set is_private=false,project_stage='completed';
  begin
    perform feed_set_disclosure(project,'Лето',true);
    raise exception 'expected closed project';
  exception when others then assert sqlerrm = 'project unavailable'; end;
  update castings set project_stage='accepting_applications';
  perform feed_set_disclosure(project,'Лето',true);
  perform set_config('test.uid',parent::text,true);
  update casting_responses set status='reserve';
  begin
    perform feed_publish_reviewed(child,'Аня',true,true,true,null,project,'Лето');
    raise exception 'expected stale status';
  exception when others then assert sqlerrm = 'approval unavailable'; end;
  update casting_responses set status='approved';
  news_post := feed_publish_reviewed(child,'Аня',true,true,true,null,project,'Лето');
  assert (select body = 'Аня · Утверждение на проект «Лето»' from posts where id=news_post);
  set local role authenticated;
  -- A child's profile, or one without a birth date: only its owner or the agency.
  perform set_config('test.uid',stranger::text,true);
  begin
    insert into posts(author_id,kind,profile_id) values(stranger,'repost',child);
    raise exception 'expected restricted profile';
  exception when insufficient_privilege then null; end;
  begin
    insert into posts(author_id,kind,profile_id) values(stranger,'repost',unknown_id);
    raise exception 'expected restricted profile without a birth date';
  exception when insufficient_privilege then null; end;
  perform set_config('test.admin','yes',true);
  insert into posts(author_id,kind,profile_id,city) values(stranger,'repost',child,'Москва');
  perform set_config('test.admin','',true);
  perform set_config('test.uid',parent::text,true);
  insert into posts(author_id,kind,profile_id,city) values(parent,'repost',unknown_id,'Москва');
  update posts set comments_enabled=true,city='Москва' where profile_id=unknown_id;
  assert (select count(*)=2 from posts where profile_id in (child,unknown_id)
    and not comments_enabled and city=''), 'a child profile opened comments or a place';
  begin
    insert into posts(author_id,kind,auto) values(parent,'booked',true);
    raise exception 'expected old client denied';
  exception when insufficient_privilege then null; end;
  begin
    update posts set body='changed' where id=news_post;
    raise exception 'unexpected edit';
  exception when others then assert sqlerrm='reviewed_post_locked'; end;
  begin
    insert into post_media(post_id,media_type,url) values(media_post,'image','another');
    raise exception 'unexpected second photo';
  exception when others then assert sqlerrm='reviewed_post_locked'; end;
  insert into posts(author_id,kind,profile_id) values(parent,'repost',adult);
  insert into posts(author_id,kind,body) values(parent,'text','manual');
  begin
    update posts set profile_id=child where body='manual';
    raise exception 'expected target guard';
  exception when others then assert sqlerrm='cannot change publication target'; end;
  update posts set body='ordinary edit' where body='manual';
  reset role;
  select count(*) into rows_count from get_feed() where id in (media_post,news_post);
  assert rows_count = 2;
  insert into user_profiles(user_id,full_name) values(parent,'Автор');
  perform set_config('test.uid',stranger::text,true);
  set local role authenticated;
  insert into posts(author_id,kind,repost_of) values(stranger,'repost',news_post);
  insert into posts(author_id,kind,repost_of,city) values(stranger,'repost',media_post,'Москва');
  update posts set comments_enabled=true where repost_of=media_post;
  assert (select count(*)=2 from posts where repost_of in (news_post,media_post)
    and not comments_enabled and city=''), 'a repost reopened comments under a child';
  assert exists(select 1 from get_feed() where repost_of=news_post
    and repost_author_name='Автор' and repost_body like 'Аня%'), 'missing preview';
  perform set_config('test.uid',parent::text,true);
  perform delete_post(news_post);
  perform set_config('test.uid',stranger::text,true);
  assert exists(select 1 from get_feed() where repost_of=news_post
    and repost_author_name='' and repost_body=''), 'deleted preview exposed';
  reset role;
  perform set_config('test.uid',owner::text,true);
  insert into castings(id,title,project_stage)
    values(gen_random_uuid(),'Осень','accepting_applications');
  assert (select created_by = owner from castings where title='Осень'), 'the creator owns a new casting';
end;
$$;

-- PK 1.1.2. Replaces step 43. Run on a test database first, after feed_mvp,
-- feed_reposts, push_notifications, catalog_paid_visibility and casting stages/status.
-- No historical posts, responses or opt-outs are rewritten. Never reinstall step 43.
begin;

drop trigger if exists profiles_feed_autopost_media on public.profiles;
drop trigger if exists castings_feed_autopost on public.castings;
drop trigger if exists casting_responses_feed_autopost on public.casting_responses;
drop function if exists public.feed_autopost_profile_media();
drop function if exists public.feed_autopost_casting();
drop function if exists public.feed_autopost_booked();
drop function if exists public.feed_autopost_allowed(uuid);

-- Old clients may still write this flag. No publication reads it.
alter table public.notification_preferences
  add column if not exists autopost_enabled boolean not null default false;
alter table public.notification_preferences alter column autopost_enabled set default false;

-- The account that creates a casting owns it. Castings created earlier keep
-- no owner until one is set by hand: nobody is assumed to speak for a client.
alter table public.castings
  add column if not exists created_by uuid references auth.users(id) on delete set null;
alter table public.castings alter column created_by set default auth.uid();

-- Only the project's known owner can permit an announcement. No client table access.
create table if not exists public.feed_project_disclosures (
  casting_id uuid primary key references public.castings(id) on delete cascade,
  owner_id uuid not null references auth.users(id) on delete cascade,
  title text not null,
  approved_at timestamptz not null default now()
);
create table if not exists public.feed_publication_receipts (
  author_id uuid not null references auth.users(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  source_key text not null,
  post_id uuid not null unique references public.posts(id) on delete cascade,
  representative_confirmed boolean not null,
  confirmed_at timestamptz not null default now(),
  primary key (author_id, profile_id, source_key)
);
alter table public.feed_project_disclosures enable row level security;
alter table public.feed_publication_receipts enable row level security;
revoke all on public.feed_project_disclosures, public.feed_publication_receipts
  from public, anon, authenticated;

-- Optional visibility/owner columns vary across installations. Missing owner = no disclosure.
create or replace function public.feed_disclosable_project(c public.castings)
returns boolean language sql stable set search_path = '' as $$
  select coalesce(c.project_stage in ('accepting_applications','shortlist','callback','approval','shoot')
    and btrim(c.title) <> ''
    -- If a flag exists but its value is unknown, fail closed. Only absent
    -- columns may use the defaults required by earlier schemas.
    and coalesce(to_jsonb(c)->'is_private','false'::jsonb) = 'false'::jsonb
    and coalesce(to_jsonb(c)->'is_closed','false'::jsonb) = 'false'::jsonb
    and coalesce(to_jsonb(c)->'is_hidden','false'::jsonb) = 'false'::jsonb
    and coalesce(to_jsonb(c)->'visibility','"public"'::jsonb) = '"public"'::jsonb
    and coalesce(to_jsonb(c)->'is_public','true'::jsonb) = 'true'::jsonb, false)
$$;
-- Invalidate approval when a project closes, changes owner or changes name.
create or replace function public.feed_reset_disclosure()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if not public.feed_disclosable_project(new) or new.title is distinct from old.title
     or (to_jsonb(new)->>'created_by') is distinct from (to_jsonb(old)->>'created_by') then
    delete from public.feed_project_disclosures where casting_id = new.id;
  end if;
  return new;
end;
$$;
drop trigger if exists feed_reset_disclosure on public.castings;
create trigger feed_reset_disclosure after update on public.castings
  for each row execute function public.feed_reset_disclosure();

create or replace function public.feed_set_disclosure(p_casting uuid, p_title text, p_allowed boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
begin
  if actor is null or p_allowed is null then raise exception 'not permitted'; end if;
  perform 1 from public.castings c
    where c.id = p_casting and to_jsonb(c)->>'created_by' = actor::text
      and c.title = p_title and public.feed_disclosable_project(c) for update;
  if not found then raise exception 'project unavailable'; end if;
  if p_allowed then
    insert into public.feed_project_disclosures(casting_id,owner_id,title)
    values (p_casting,actor,p_title) on conflict (casting_id) do nothing;
  else
    delete from public.feed_project_disclosures where casting_id = p_casting;
  end if;
end;
$$;

-- The client submits the exact preview. Rebuild and compare under row locks at publication.
create or replace function public.feed_my_publications()
returns jsonb language sql stable security definer set search_path = '' as $$
  with mine as (
    select p.id, p.full_name, p.photo_urls,
      case when p.birth_date is null or p.birth_date > timezone('UTC', now())::date then null
           else p.birth_date > (timezone('UTC',now())::date - interval '18 years')::date end as minor
    from public.profiles p
    where p.user_id = auth.uid() and p.status = 'approved'
      and public.profile_billing_is_active(p.id)
  )
  select jsonb_build_object(
    'account', auth.uid(),
    'profiles', coalesce((select jsonb_agg(jsonb_build_object(
      'id', m.id, 'name', m.full_name, 'minor', m.minor,
      'photos', case when m.minor is null then '[]'::jsonb else coalesce((
        select jsonb_agg(x.url order by x.pos)
        from unnest(m.photo_urls) with ordinality x(url,pos)
        where btrim(x.url) <> '' and not exists (
          select 1 from public.feed_publication_receipts r
          where r.author_id = auth.uid() and r.profile_id = m.id
            and r.source_key = 'photo:' || md5(x.url))
      ), '[]'::jsonb) end,
      'bookings', case when m.minor is null then '[]'::jsonb else coalesce((
        select jsonb_agg(jsonb_build_object('id',c.id,'title',c.title) order by c.title,c.id)
        from public.casting_responses a
        join public.castings c on c.id = a.casting_id
        join public.feed_project_disclosures d on d.casting_id = c.id and d.title = c.title
          and d.owner_id::text = to_jsonb(c)->>'created_by'
        where a.profile_id = m.id and a.user_id = auth.uid() and a.status = 'approved'
          and public.feed_disclosable_project(c)
          and not exists (select 1 from public.feed_publication_receipts r
            where r.author_id = auth.uid() and r.profile_id = m.id
              and r.source_key = 'booking:' || c.id::text)
      ),'[]'::jsonb) end
    ) order by m.full_name,m.id) from mine m), '[]'::jsonb),
    'projects', coalesce((select jsonb_agg(jsonb_build_object(
      'id', c.id, 'title', c.title, 'allowed', d.casting_id is not null
    ) order by c.title,c.id)
    from public.castings c left join public.feed_project_disclosures d
      on d.casting_id = c.id and d.owner_id = auth.uid() and d.title = c.title
    where to_jsonb(c)->>'created_by' = auth.uid()::text
      and public.feed_disclosable_project(c)), '[]'::jsonb)
  )
$$;

create or replace function public.feed_publish_reviewed(
  p_profile uuid, p_name text, p_minor boolean, p_confirmed boolean,
  p_representative boolean, p_photo text, p_casting uuid, p_title text,
  p_english boolean default false
) returns uuid language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  today date := timezone('UTC', now())::date;
  pr public.profiles%rowtype;
  source text;
  printed text := '';
  posted uuid;
begin
  if actor is null or p_confirmed is not true or p_minor is null
      or (p_minor and p_representative is not true)
      or (p_photo is null) = (p_casting is null) then
    raise exception 'missing confirmation or target';
  end if;
  select * into pr from public.profiles p where p.id = p_profile
    and p.user_id = actor and p.full_name = p_name and p.status = 'approved'
    and p.birth_date <= today and public.profile_billing_is_active(p.id)
    and (p.birth_date > (today - interval '18 years')::date) = p_minor
    for share;
  if not found then raise exception 'profile unavailable'; end if;

  if p_photo is not null then
    if p_title is not null or btrim(p_photo) = '' or (p_photo = any(pr.photo_urls)) is not true then
      raise exception 'photo unavailable';
    end if;
    source := 'photo:' || md5(p_photo);
  else
    perform 1 from public.castings c
      where c.id = p_casting and c.title = p_title and public.feed_disclosable_project(c)
      for share;
    if not found then raise exception 'project unavailable'; end if;
    perform 1 from public.feed_project_disclosures d
      join public.castings c on c.id = d.casting_id and d.owner_id::text = to_jsonb(c)->>'created_by'
      join public.casting_responses a on a.casting_id = c.id
      where d.casting_id = p_casting and d.title = p_title and a.status = 'approved'
        and a.profile_id = p_profile and a.user_id = actor for share of d,a;
    if not found then raise exception 'approval unavailable'; end if;
    source := 'booking:' || p_casting::text;
    printed := case when p_english then p_name || ' · Booked for “' || p_title || '”'
      else p_name || ' · Утверждение на проект «' || p_title || '»' end;
  end if;

  -- Intentionally no profile_id/casting_id: get_feed would join the *current*
  -- profile cover, full name and title. Only publish the reviewed snapshot.
  insert into public.posts(author_id, kind, body, visibility, auto, comments_enabled, city)
    values (actor, case when p_photo is null then 'text' else 'media' end,
      printed,'public',false,not p_minor,'') returning id into posted;
  if p_photo is not null then
    insert into public.post_media(post_id,position,media_type,url)
      values(posted,0,'image',p_photo);
  end if;
  -- The unique key rolls back the post + media on a duplicate/concurrent confirmation.
  insert into public.feed_publication_receipts(author_id,profile_id,source_key,post_id,representative_confirmed)
    values(actor,p_profile,source,posted,p_minor);
  return posted;
end;
$$;

revoke all on function public.feed_my_publications() from public, anon;
revoke all on function public.feed_set_disclosure(uuid,text,boolean) from public, anon;
revoke all on function public.feed_publish_reviewed(uuid,text,boolean,boolean,boolean,text,uuid,text,boolean) from public, anon;
grant execute on function public.feed_my_publications() to authenticated;
grant execute on function public.feed_set_disclosure(uuid,text,boolean) to authenticated;
grant execute on function public.feed_publish_reviewed(uuid,text,boolean,boolean,boolean,text,uuid,text,boolean) to authenticated;

-- Keep manual posts and reposts. Disallow impersonating the old automatic events.
-- The profile of a minor, or one without a birth date, is shared only by its
-- owner or the agency; anyone may share an adult's.
create or replace function public.feed_manual_target_allowed(
  p_kind text, p_profile uuid, p_casting uuid, p_source uuid
) returns boolean language sql stable security invoker set search_path = '' as $$
  select case when p_kind in ('text','media') then
    num_nonnulls(p_profile,p_casting,p_source) = 0
  when p_kind = 'repost' and num_nonnulls(p_profile,p_casting,p_source) = 1 then
    case when p_profile is not null then exists (
      select 1 from public.profiles pr where pr.id = p_profile and pr.status = 'approved'
        and public.profile_billing_is_active(pr.id)
        and (pr.birth_date <= (timezone('UTC',now())::date - interval '18 years')::date
          or pr.user_id = auth.uid() or public.current_user_is_admin() is true))
      when p_casting is not null then exists (
        select 1 from public.castings c where c.id = p_casting
          and public.feed_disclosable_project(c) and c.project_stage = 'accepting_applications')
      else exists (
        select 1 from public.posts src where src.id = p_source and src.visibility = 'public'
          and public.feed_post_visible(src))
    end
  else false end
$$;

-- The rule runs as the author, so the author must be able to ask this.
grant execute on function public.current_user_is_admin() to authenticated;
drop policy if exists feed_manual_only on public.posts;
create policy feed_manual_only on public.posts as restrictive for insert to authenticated, anon
  with check (not auto and public.feed_manual_target_allowed(kind, profile_id, casting_id, repost_of));

-- Comments and the place stay off wherever a child may be shown: a link to a
-- profile that is not a confirmed adult, or a repost of a post that has them
-- off. posts_minor_defaults covers only the insert and the cached age.
create or replace function public.feed_keep_limits()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if (new.profile_id is not null and not exists (
        select 1 from public.profiles pr where pr.id = new.profile_id
          and pr.birth_date <= (timezone('UTC',now())::date - interval '18 years')::date))
     or (new.repost_of is not null and exists (
        select 1 from public.posts src
        where src.id = new.repost_of and not src.comments_enabled)) then
    new.comments_enabled := false;
    new.city := '';
  end if;
  return new;
end;
$$;
drop trigger if exists feed_keep_limits on public.posts;
create trigger feed_keep_limits before insert or update of comments_enabled, city
  on public.posts for each row execute function public.feed_keep_limits();

-- A regular edit cannot convert a post to an automatic/linked post or substitute
-- another target. Do not apply this restriction to counters or FK maintenance.
create or replace function public.feed_lock_post_target()
returns trigger language plpgsql security invoker set search_path = '' as $$
begin
  if current_user in ('authenticated','anon') and
     (new.id,new.author_id,new.auto,new.kind,new.profile_id,new.casting_id,new.repost_of)
       is distinct from
     (old.id,old.author_id,old.auto,old.kind,old.profile_id,old.casting_id,old.repost_of) then
    raise exception 'cannot change publication target';
  end if;
  return new;
end;
$$;
drop trigger if exists feed_lock_post_target on public.posts;
create trigger feed_lock_post_target before update of id,author_id,auto,kind,profile_id,casting_id,repost_of
  on public.posts for each row execute function public.feed_lock_post_target();

-- Only the reviewed snapshot is covered by the confirmation. This trigger
-- does not participate in soft deletion, counters, or ordinary feed edits.
create or replace function public.feed_protect_reviewed()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  target uuid;
  previous uuid;
begin
  if tg_table_name = 'posts' then
    target := old.id;
    if (new.body,new.comments_enabled,new.city,new.visibility) is not distinct from
       (old.body,old.comments_enabled,old.city,old.visibility) then return new; end if;
  else
    if tg_op <> 'DELETE' then target := new.post_id; end if;
    if tg_op <> 'INSERT' then previous := old.post_id; end if;
  end if;
  if exists (select 1 from public.feed_publication_receipts r
      join public.posts p on p.id = r.post_id
      where r.post_id in (target,previous)) then
    raise exception 'reviewed_post_locked' using errcode = 'P0001';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$$;
drop trigger if exists feed_reviewed_text on public.posts;
create trigger feed_reviewed_text before update of body,comments_enabled,city,visibility
  on public.posts for each row execute function public.feed_protect_reviewed();
drop trigger if exists feed_reviewed_media on public.post_media;
create trigger feed_reviewed_media before insert or update or delete
  on public.post_media for each row execute function public.feed_protect_reviewed();

commit;

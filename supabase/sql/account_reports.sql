-- A report on an account itself, next to reports on a post, a comment and a
-- profile. It works for an account that has no profile at all, and the
-- moderator sees which account it is about.
-- Run after moderation_v2.sql; run it again whenever moderation_v2.sql is
-- run, because the two moderator functions below replace the ones defined
-- there. Safe to run again.

create table if not exists public.account_reports (
  id uuid primary key default gen_random_uuid(),
  reported_user_id uuid not null references auth.users(id) on delete cascade,
  reporter_user_id uuid not null references auth.users(id) on delete cascade,
  reason text not null,
  comment text not null default '',
  status text not null default 'open'
    check (status in ('open', 'reviewing', 'resolved', 'dismissed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (reported_user_id <> reporter_user_id),
  unique (reported_user_id, reporter_user_id)
);

create index if not exists account_reports_status_created_idx
  on public.account_reports (status, created_at desc);

-- Rows are written only by report_account() and by the moderator functions.
-- Moderators may read the table: the admin desk counts open reports.
alter table public.account_reports enable row level security;

drop policy if exists "account_reports_admin_read" on public.account_reports;
create policy "account_reports_admin_read"
  on public.account_reports for select
  to authenticated
  using (public.current_user_is_admin());

-- Moderators may delete report rows (test reports, mistakes) from
-- Admin → Safety, as for the other kinds of reports.
drop policy if exists "account_reports_admin_delete" on public.account_reports;
create policy "account_reports_admin_delete"
  on public.account_reports for delete
  to authenticated
  using (public.current_user_is_admin());

revoke all on public.account_reports from public;
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on public.account_reports from anon;
  end if;
  if exists (select 1 from pg_roles where rolname = 'authenticated') then
    revoke all on public.account_reports from authenticated;
    grant select, delete on public.account_reports to authenticated;
  end if;
end;
$$;

-- One report per pair: reporting the same account again updates the reason
-- and opens the report again.
create or replace function public.report_account(
  p_user_id uuid,
  p_reason text,
  p_note text default ''
)
returns void
language plpgsql
security definer
set search_path = public
as $report_account$
declare
  v_me uuid := auth.uid();
begin
  if v_me is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;
  if p_user_id is null or p_user_id = v_me then
    raise exception 'cannot report this account' using errcode = '22023';
  end if;
  if not exists (select 1 from public.user_profiles up where up.user_id = p_user_id) then
    return; -- the account is already gone
  end if;
  insert into public.account_reports
    (reported_user_id, reporter_user_id, reason, comment, status)
  values
    (p_user_id, v_me, coalesce(nullif(btrim(p_reason), ''), 'other'),
     left(coalesce(btrim(p_note), ''), 500), 'open')
  on conflict (reported_user_id, reporter_user_id) do update
    set reason = excluded.reason,
        comment = excluded.comment,
        status = 'open',
        updated_at = now();
end;
$report_account$;

revoke all on function public.report_account(uuid, text, text) from public;
grant execute on function public.report_account(uuid, text, text) to authenticated;
-- On Supabase a new function is also granted to anon directly; a plain test
-- database may have no such role. The function refuses a caller without an
-- account itself, so this only keeps the rights as narrow as intended.
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on function public.report_account(uuid, text, text) from anon;
  end if;
end;
$$;

-- The moderator's list: the same function as in moderation_v2.sql with one
-- more source, the reports on accounts (kind "account").
-- Reports that wait for a decision come first, the oldest of them first (the
-- 24-hour clock runs from it); the decided ones follow, the newest first. So
-- the limit cuts the history, not the queue.
create or replace function public.admin_list_reports(p_limit integer default 300)
returns table (
  report_id uuid,
  report_table text,
  kind text,              -- post | comment | profile | account
  target_id uuid,         -- post id | comment id | profile id | user id
  post_id uuid,
  reason text,
  note text,
  status text,
  created_at timestamptz,
  reporter_id uuid,
  reporter_name text,
  content_text text,
  content_image text,
  author_id uuid,
  author_name text,
  author_tag text,
  content_removed boolean,
  author_suspended boolean
)
language sql
stable
security definer
set search_path = public
as $$
  with reps as (
    -- post reports (and legacy comment reports)
    select
      r.id as report_id,
      'post_reports'::text as report_table,
      case when public.moderation_legacy_comment_id(r.comment) is null then 'post' else 'comment' end as kind,
      coalesce(public.moderation_legacy_comment_id(r.comment), r.post_id) as target_id,
      r.post_id,
      r.reason,
      case
        when public.moderation_legacy_comment_id(r.comment) is null then r.comment
        when position(E'\n' in r.comment) > 0 then substr(r.comment, position(E'\n' in r.comment) + 1)
        else ''
      end as note,
      r.status,
      r.created_at,
      r.reporter_user_id as reporter_id,
      public.moderation_legacy_comment_id(r.comment) as legacy_comment_id,
      r.comment as raw_note
    from public.post_reports r
    union all
    select
      cr.id, 'comment_reports', 'comment', cr.comment_id, cr.post_id,
      cr.reason, cr.comment, cr.status, cr.created_at, cr.reporter_user_id,
      null::uuid, ''
    from public.comment_reports cr
    union all
    select
      pr.id, 'profile_reports', 'profile', pr.profile_id, null::uuid,
      pr.reason, pr.comment, pr.status, pr.created_at, pr.reporter_user_id,
      null::uuid, ''
    from public.profile_reports pr
    union all
    select
      ar.id, 'account_reports', 'account', ar.reported_user_id, null::uuid,
      ar.reason, ar.comment, ar.status, ar.created_at, ar.reporter_user_id,
      null::uuid, ''
    from public.account_reports ar
  )
  select
    x.report_id,
    x.report_table,
    x.kind,
    x.target_id,
    x.post_id,
    x.reason,
    coalesce(x.note, ''),
    coalesce(x.status, 'open'),
    x.created_at,
    x.reporter_id,
    coalesce(nullif(btrim(rup.full_name), ''), nullif(btrim(rup.company_name), ''),
             nullif(btrim(rup.email), ''), ''),
    -- content
    case x.kind
      when 'post' then coalesce(p.body, '')
      when 'comment' then coalesce(c.body, cr2.comment_body,
        substring(x.raw_note from '«(.*)»'), '')
      else coalesce(prof.full_name, '')
    end,
    case x.kind
      when 'post' then coalesce(
        (select nullif(m.thumbnail_url, '') from public.post_media m
          where m.post_id = p.id order by m.position limit 1),
        (select m.url from public.post_media m
          where m.post_id = p.id and m.media_type = 'image' order by m.position limit 1),
        '')
      when 'profile' then coalesce(prof.cover_photo_url, '')
      when 'account' then coalesce(aup.avatar_url, '')
      else ''
    end,
    -- author
    a.author_id,
    coalesce(nullif(btrim(aup.full_name), ''), nullif(btrim(aup.company_name), ''), ''),
    case when lower(coalesce(aup.account_tag_visibility, 'public')) = 'hidden'
      then '' else coalesce(aup.account_tag, '') end,
    case x.kind
      when 'post' then p.id is null or p.deleted_at is not null
      when 'comment' then c.id is null
      -- an account has no content of its own to take down
      when 'account' then false
      else prof.id is null or prof.status <> 'approved'
    end,
    public.user_is_suspended(a.author_id)
  from reps x
  left join public.posts p on x.kind = 'post' and p.id = x.target_id
  left join public.post_comments c on x.kind = 'comment' and c.id = x.target_id
  left join lateral (
    select cr.comment_body, cr.comment_author_id
    from public.comment_reports cr
    where x.kind = 'comment' and cr.comment_id = x.target_id
    limit 1
  ) cr2 on true
  left join public.profiles prof on x.kind = 'profile' and prof.id = x.target_id
  left join lateral (
    select case x.kind
      when 'post' then p.author_id
      when 'comment' then coalesce(c.author_id, cr2.comment_author_id)
      when 'account' then x.target_id
      else prof.user_id
    end as author_id
  ) a on true
  left join public.user_profiles aup on aup.user_id = a.author_id
  left join public.user_profiles rup on rup.user_id = x.reporter_id
  where public.current_user_is_admin()
  order by
    (coalesce(x.status, 'open') in ('open', 'in_review', 'reviewing')) desc,
    case when coalesce(x.status, 'open') in ('open', 'in_review', 'reviewing')
      then x.created_at end asc,
    x.created_at desc
  limit least(greatest(coalesce(p_limit, 300), 1), 1000);
$$;

grant execute on function public.admin_list_reports(integer) to authenticated;

-- One decision for every report on one target: the same function as in
-- moderation_v2.sql with the kind "account".
--   p_kind:     post | comment | profile | account
--   p_decision: dismiss | remove | remove_and_suspend
--   For an account "remove" closes the reports as reviewed; nothing is taken
--   down and the account stays. "remove_and_suspend" suspends the account.
-- The reports are closed first and the decision is carried out only when at
-- least one report was still waiting for it. A second decision on the same
-- target (another moderator, a stale screen, a repeated tap) finds no open
-- report, changes nothing and returns 0: content is not taken down, nobody is
-- suspended and nobody is notified twice.
create or replace function public.admin_resolve_reports(
  p_kind text,
  p_target_id uuid,
  p_decision text,
  p_note text default ''
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_author uuid;
  v_post uuid;
  v_status text;
  v_count integer := 0;
  v_n integer;
  v_part uuid[];
  v_reporters uuid[] := '{}'::uuid[];
  v_reporter uuid;
  v_checked text;   -- «Мы проверили …»
  v_removed text;   -- «… пост удалён»
  v_yours text;     -- «Ваш … удалён»
  v_changed integer := 0;
begin
  if not public.current_user_is_admin() then
    raise exception 'admins only' using errcode = '42501';
  end if;
  if p_decision not in ('dismiss', 'remove', 'remove_and_suspend') then
    raise exception 'unknown decision %', p_decision using errcode = '22023';
  end if;
  v_status := case when p_decision = 'dismiss' then 'dismissed' else 'resolved' end;

  -- whose content it is, and the wording of the notifications
  if p_kind = 'post' then
    select author_id, id into v_author, v_post from public.posts where id = p_target_id;
    v_checked := 'пост';
    v_removed := 'пост удалён';
    v_yours := 'Ваш пост удалён';
  elsif p_kind = 'comment' then
    select author_id, post_id into v_author, v_post
      from public.post_comments where id = p_target_id;
    if v_author is null then
      select comment_author_id, post_id into v_author, v_post
        from public.comment_reports where comment_id = p_target_id limit 1;
    end if;
    v_checked := 'комментарий';
    v_removed := 'комментарий удалён';
    v_yours := 'Ваш комментарий удалён';
  elsif p_kind = 'profile' then
    select user_id into v_author from public.profiles where id = p_target_id;
    v_checked := 'анкету';
    v_removed := 'анкета снята с публикации';
    v_yours := 'Ваша анкета снята с публикации';
  elsif p_kind = 'account' then
    -- the report is about the account itself: there is nothing to take
    -- down, the decision is about the reports and, if chosen, a suspension
    v_author := p_target_id;
    v_checked := 'аккаунт';
    v_removed := 'меры приняты';
    v_yours := '';
  else
    raise exception 'unknown kind %', p_kind using errcode = '22023';
  end if;

  -- the reports that still wait for a decision; the reporters are taken from
  -- the rows this very call has closed
  if p_kind = 'post' then
    with done as (
      update public.post_reports set status = v_status, updated_at = now()
       where post_id = p_target_id
         and public.moderation_legacy_comment_id(comment) is null
         and coalesce(status, 'open') in ('open', 'in_review', 'reviewing')
      returning reporter_user_id
    )
    select count(*)::integer, array_agg(reporter_user_id) into v_n, v_part from done;
    v_count := v_count + v_n;
    v_reporters := v_reporters || coalesce(v_part, '{}'::uuid[]);
  elsif p_kind = 'comment' then
    with done as (
      update public.comment_reports set status = v_status, updated_at = now()
       where comment_id = p_target_id
         and coalesce(status, 'open') in ('open', 'in_review', 'reviewing')
      returning reporter_user_id
    )
    select count(*)::integer, array_agg(reporter_user_id) into v_n, v_part from done;
    v_count := v_count + v_n;
    v_reporters := v_reporters || coalesce(v_part, '{}'::uuid[]);
    with done as (
      update public.post_reports set status = v_status, updated_at = now()
       where public.moderation_legacy_comment_id(comment) = p_target_id
         and coalesce(status, 'open') in ('open', 'in_review', 'reviewing')
      returning reporter_user_id
    )
    select count(*)::integer, array_agg(reporter_user_id) into v_n, v_part from done;
    v_count := v_count + v_n;
    v_reporters := v_reporters || coalesce(v_part, '{}'::uuid[]);
  elsif p_kind = 'profile' then
    with done as (
      update public.profile_reports set status = v_status, updated_at = now()
       where profile_id = p_target_id
         and coalesce(status, 'open') in ('open', 'reviewing', 'in_review')
      returning reporter_user_id
    )
    select count(*)::integer, array_agg(reporter_user_id) into v_n, v_part from done;
    v_count := v_count + v_n;
    v_reporters := v_reporters || coalesce(v_part, '{}'::uuid[]);
  else
    with done as (
      update public.account_reports set status = v_status, updated_at = now()
       where reported_user_id = p_target_id
         and coalesce(status, 'open') in ('open', 'reviewing', 'in_review')
      returning reporter_user_id
    )
    select count(*)::integer, array_agg(reporter_user_id) into v_n, v_part from done;
    v_count := v_count + v_n;
    v_reporters := v_reporters || coalesce(v_part, '{}'::uuid[]);
  end if;

  -- nothing was waiting for a decision: it has been taken already
  if v_count = 0 then
    return 0;
  end if;

  -- the content
  if p_decision in ('remove', 'remove_and_suspend') then
    if p_kind = 'post' then
      update public.posts set deleted_at = now()
       where id = p_target_id and deleted_at is null;
    elsif p_kind = 'comment' then
      delete from public.post_comments where id = p_target_id;
    elsif p_kind = 'profile' then
      -- only a published profile is taken down; a pending one stays in the
      -- moderation queue
      update public.profiles
         set status = 'rejected',
             moderation_comment = coalesce(nullif(btrim(p_note), ''), 'Снята модератором по жалобе')
       where id = p_target_id and status = 'approved';
    end if;
    get diagnostics v_changed = row_count;
    if p_kind = 'account' then
      v_changed := 0;
    end if;
  end if;

  if p_decision = 'remove_and_suspend' and v_author is not null then
    perform public.admin_suspend_user(
      v_author,
      coalesce(nullif(btrim(p_note), ''), 'Жалоба: ' || v_checked)
    );
  end if;

  -- notifications: every reporter gets the outcome, once
  for v_reporter in
    select distinct u from unnest(v_reporters) as u where u is not null
  loop
    perform public.enqueue_app_notification(
      v_reporter,
      'Жалоба рассмотрена',
      case when p_decision = 'dismiss'
        then 'Мы проверили ' || v_checked || ' и не нашли нарушений правил. Спасибо, что сообщили.'
        else 'Мы рассмотрели вашу жалобу: ' || v_removed || '. Спасибо, что сообщили.'
      end,
      '/notifications',
      'report_resolved',
      jsonb_build_object('kind', p_kind, 'target_id', p_target_id, 'decision', p_decision)
    );
  end loop;

  -- the author is told when this decision removed their content (a
  -- suspended author cannot sign in, so nothing is sent then)
  if p_decision = 'remove' and v_changed > 0 and v_author is not null then
    perform public.enqueue_app_notification(
      v_author,
      'Контент удалён модератором',
      v_yours || ' за нарушение правил PK Management. '
        || 'Повторные нарушения приводят к блокировке аккаунта.',
      '/notifications',
      'content_removed',
      jsonb_build_object('kind', p_kind, 'target_id', p_target_id)
    );
  end if;

  return v_count;
end;
$$;

grant execute on function public.admin_resolve_reports(text, uuid, text, text) to authenticated;

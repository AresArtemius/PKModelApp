-- Decisions on status requests and account merges.
--
-- A request is decided once: the row is locked while the decision is written
-- and anything but a waiting request is refused with «Pending request not
-- found», the same answer admin_decide_profile_slot_request already gives.
-- An approved status request never replaces the admin role. A merge is
-- refused when the number has no digits to match by, when more than one other
-- account matches it, and when the account it would delete is an admin; the
-- sign-in phone is stored as digits only, the way GoTrue keeps it.
--
-- Apply after account_merge_requests.sql and fix_user_roles_updated_at.sql.
-- Safe to apply more than once.

create or replace function public.admin_decide_casting_agent_application(
  p_application_id uuid,
  p_approved boolean,
  p_comment text default ''
)
returns void
language plpgsql
security definer
set search_path = public
set row_security = off
as $admin_decide_casting_agent_application$
declare
  v_application public.casting_agent_applications%rowtype;
  v_requested_account_type text;
begin
  if not public.current_user_is_admin() then
    raise exception 'Only admins can decide casting agent applications';
  end if;

  -- Locked until this decision is written: a second admin working from a
  -- stale list waits here and then finds the request already decided.
  select *
  into v_application
  from public.casting_agent_applications
  where id = p_application_id
  for update;

  if v_application.id is null or v_application.status <> 'pending' then
    raise exception 'Pending request not found';
  end if;

  v_requested_account_type :=
    public.normalize_account_type(v_application.requested_account_type);

  update public.casting_agent_applications
  set status = case when p_approved then 'approved' else 'rejected' end,
      comment = coalesce(p_comment, ''),
      decided_at = now(),
      decided_by = auth.uid(),
      updated_at = now()
  where id = p_application_id;

  if p_approved then
    -- An admin keeps the admin role, as in set_account_status.
    insert into public.user_roles (user_id, role, updated_at)
    values (v_application.user_id, 'casting_agent', now())
    on conflict (user_id)
    do update set role = 'casting_agent', updated_at = now()
    where lower(public.user_roles.role) <> 'admin';

    update public.user_profiles
    set account_type = v_requested_account_type, updated_at = now()
    where user_id = v_application.user_id;
  end if;
end;
$admin_decide_casting_agent_application$;

revoke all on function public.admin_decide_casting_agent_application(uuid, boolean, text)
  from public, anon;
grant execute on function public.admin_decide_casting_agent_application(uuid, boolean, text)
  to authenticated;

create or replace function public.admin_decide_account_merge_request(
  p_request_id uuid,
  p_approved boolean,
  p_admin_note text default ''
)
returns void
language plpgsql
security definer
set search_path = public
set row_security = off
as $admin_decide_account_merge_request$
declare
  v_request public.account_merge_requests%rowtype;
  v_requested_phone text;
  v_requested_phone_digits text;
  v_source_user_id uuid;
  v_matches integer;
  v_target_phone text;
begin
  if not public.current_user_is_admin() then
    raise exception 'Only admins can decide account merge requests';
  end if;

  -- Locked until this decision is written; see the status requests above.
  select *
  into v_request
  from public.account_merge_requests
  where id = p_request_id
  for update;

  if v_request.id is null or v_request.status <> 'pending' then
    raise exception 'Pending request not found';
  end if;

  v_requested_phone := nullif(btrim(coalesce(v_request.requested_phone, '')), '');
  v_requested_phone_digits := regexp_replace(coalesce(v_requested_phone, ''), '[^0-9]', '', 'g');

  if p_approved and v_requested_phone is null then
    raise exception 'Requested phone is empty';
  end if;

  -- Accounts are matched by digits. Without digits every account that has no
  -- phone would match.
  if p_approved and length(v_requested_phone_digits) < 6 then
    raise exception 'Requested phone is invalid';
  end if;

  update public.account_merge_requests
  set status = case when p_approved then 'approved' else 'rejected' end,
      admin_note = coalesce(p_admin_note, ''),
      decided_at = now(),
      decided_by = auth.uid(),
      updated_at = now()
  where id = p_request_id;

  if p_approved then
    select count(*), (array_agg(u.id))[1]
    into v_matches, v_source_user_id
    from auth.users u
    where u.id <> v_request.requester_user_id
      and (
        regexp_replace(coalesce(u.phone, ''), '[^0-9]', '', 'g') = v_requested_phone_digits
        or exists (
          select 1
          from public.user_profiles up
          where up.user_id = u.id
            and regexp_replace(coalesce(up.phone, ''), '[^0-9]', '', 'g') = v_requested_phone_digits
        )
      );

    -- The account found here is deleted below. Never pick one of several.
    if v_matches > 1 then
      raise exception 'Several accounts match this phone';
    end if;

    if v_source_user_id is not null and exists (
      select 1
      from public.user_roles ur
      where ur.user_id = v_source_user_id
        and lower(ur.role) = 'admin'
    ) then
      raise exception 'Cannot merge an admin account';
    end if;

    select phone
    into v_target_phone
    from auth.users
    where id = v_request.requester_user_id;

    if nullif(btrim(coalesce(v_target_phone, '')), '') is not null
       and regexp_replace(coalesce(v_target_phone, ''), '[^0-9]', '', 'g') <> v_requested_phone_digits then
      raise exception 'Target account already has another phone';
    end if;

    if v_source_user_id is not null then
      update auth.users
      set phone = null,
          phone_confirmed_at = null,
          updated_at = now()
      where id = v_source_user_id;
    end if;

    update auth.users
    -- GoTrue stores phones as digits only (no «+»); keep the same shape or
    -- phone + password sign-in will not find the user.
    set phone = v_requested_phone_digits,
        phone_confirmed_at = coalesce(phone_confirmed_at, now()),
        updated_at = now()
    where id = v_request.requester_user_id;

    if to_regclass('auth.identities') is not null then
      insert into auth.identities (
        user_id,
        provider_id,
        provider,
        identity_data,
        last_sign_in_at,
        created_at,
        updated_at
      )
      values (
        v_request.requester_user_id,
        v_requested_phone,
        'phone',
        jsonb_build_object(
          'sub', v_requested_phone,
          'phone', v_requested_phone,
          'phone_verified', true
        ),
        now(),
        now(),
        now()
      )
      on conflict (provider_id, provider)
      do update set
        user_id = excluded.user_id,
        identity_data = excluded.identity_data,
        updated_at = now();
    end if;

    insert into public.user_profiles (
      user_id,
      email,
      phone,
      full_name,
      company_name,
      updated_at,
      last_seen_at
    )
    values (
      v_request.requester_user_id,
      nullif(btrim(coalesce(v_request.requester_email, '')), ''),
      v_requested_phone,
      nullif(btrim(coalesce(v_request.requester_full_name, '')), ''),
      nullif(btrim(coalesce(v_request.requester_company_name, '')), ''),
      now(),
      now()
    )
    on conflict (user_id)
    do update set
      phone = excluded.phone,
      email = coalesce(public.user_profiles.email, excluded.email),
      full_name = coalesce(public.user_profiles.full_name, excluded.full_name),
      company_name = coalesce(public.user_profiles.company_name, excluded.company_name),
      updated_at = now(),
      last_seen_at = now();

    if v_source_user_id is not null then
      if to_regclass('public.profiles') is not null then
        execute 'update public.profiles set user_id = $1 where user_id = $2'
          using v_request.requester_user_id, v_source_user_id;
      end if;

      if to_regclass('public.selection_chats') is not null then
        execute 'update public.selection_chats set model_user_id = $1 where model_user_id = $2'
          using v_request.requester_user_id, v_source_user_id;
        execute 'update public.selection_chats set agent_user_id = $1 where agent_user_id = $2'
          using v_request.requester_user_id, v_source_user_id;
      end if;

      if to_regclass('public.selection_chat_messages') is not null then
        execute 'update public.selection_chat_messages set sender_id = $1 where sender_id = $2'
          using v_request.requester_user_id, v_source_user_id;
      end if;

      if to_regclass('public.app_notifications') is not null then
        execute 'update public.app_notifications set user_id = $1 where user_id = $2'
          using v_request.requester_user_id, v_source_user_id;
      end if;

      if to_regclass('public.push_device_tokens') is not null then
        execute 'delete from public.push_device_tokens where user_id = $1'
          using v_source_user_id;
      end if;

      if to_regclass('public.user_profiles') is not null then
        execute 'delete from public.user_profiles where user_id = $1'
          using v_source_user_id;
      end if;

      if to_regclass('public.user_roles') is not null then
        execute 'delete from public.user_roles where user_id = $1'
          using v_source_user_id;
      end if;

      if to_regclass('auth.identities') is not null then
        delete from auth.identities
        where user_id = v_source_user_id;
      end if;

      delete from auth.users
      where id = v_source_user_id;
    end if;
  end if;
end;
$admin_decide_account_merge_request$;

revoke all on function public.admin_decide_account_merge_request(uuid, boolean, text)
  from public, anon;
grant execute on function public.admin_decide_account_merge_request(uuid, boolean, text)
  to authenticated;

-- The helper for a merge run by hand from the SQL editor skips its admin
-- check when nobody is signed in, so it must not be callable without a session.
do $$
begin
  if to_regprocedure('public.admin_merge_phone_into_email_account(text,text)') is not null then
    revoke all on function public.admin_merge_phone_into_email_account(text, text) from public, anon;
  end if;
end;
$$;

notify pgrst, 'reload schema';

-- Functions that only the server itself calls, and access rules left over
-- from earlier designs.
--
-- A function created in schema public can be called through the API by a
-- guest and by any signed-in account unless that right is taken away. The
-- functions below are for the notification workers, the payment webhook, the
-- Telegram bot and the database's own triggers; none of them checks who is
-- calling. They stay callable by the service role and by the triggers (which
-- run with their owner's rights) and by nobody else.
--
-- The name shown in notification texts never is a whole e-mail address.
--
-- Two rules on user_roles let an account write itself the client role, and
-- one rule on casting_responses let any signed-in account read every
-- response. The rules that replace them already exist; the old ones go.
--
-- Apply last, after the files that create these functions and rules. Safe to
-- apply more than once.

-- «Кто-то лайкнул» → name, company, @tag, or the part of the e-mail before
-- «@» when the account is empty.
create or replace function public.feed_actor_name(p_user_id uuid)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(
    (
      select coalesce(
        nullif(btrim(up.full_name), ''),
        nullif(btrim(up.company_name), ''),
        case when nullif(btrim(up.account_tag), '') is not null then '@' || up.account_tag end
      )
      from public.user_profiles up
      where up.user_id = p_user_id
      limit 1
    ),
    -- Only the part before «@»: the address itself is never shown.
    (select nullif(btrim(split_part(u.email, '@', 1)), '') from auth.users u where u.id = p_user_id),
    'Кто-то'
  );
$$;

do $$
declare
  v_sig text;
  v_fn regprocedure;
  v_name text;
begin
  foreach v_sig in array array[
    'public.send_notifications_worker_auth_headers()',
    'public.apply_yookassa_profile_payment_succeeded(text,jsonb)',
    'public.mark_yookassa_profile_payment_canceled(text,jsonb)',
    'public.create_app_notification(uuid,text,text,text)',
    'public.consume_telegram_support_link_code(text,bigint,bigint,text)',
    'public.mark_app_notification_push_attempt(uuid)',
    'public.mark_app_notification_email_status(uuid,text,text)',
    'public.feed_actor_name(uuid)',
    'public.ensure_admin_task_assignment(text,text,text,interval)',
    'public.set_profile_action_delivery_status(uuid,text,text,text)'
  ] loop
    v_fn := to_regprocedure(v_sig);
    continue when v_fn is null;
    v_name := split_part(split_part(v_sig, '(', 1), '.', 2);

    execute format('revoke all on function %s from public', v_fn);
    execute format('revoke all on function %s from anon', v_fn);
    -- A function or a table rule that runs with the caller's rights needs the
    -- caller to keep the right to call. None does today; if one appears, the
    -- signed-in right is left alone rather than breaking it.
    if not exists (
      select 1
      from pg_proc p
      join pg_namespace ns on ns.oid = p.pronamespace
      where ns.nspname = 'public'
        and not p.prosecdef
        and p.oid <> v_fn
        and position(v_name || '(' in p.prosrc) > 0
    ) and not exists (
      select 1
      from pg_policy pol
      where coalesce(pg_get_expr(pol.polqual, pol.polrelid), '') || ' '
            || coalesce(pg_get_expr(pol.polwithcheck, pol.polrelid), '') ~ (v_name || '\(')
    ) then
      execute format('revoke all on function %s from authenticated', v_fn);
    end if;
    execute format('grant execute on function %s to service_role', v_fn);
  end loop;
end;
$$;

-- An account writes itself only the ordinary role; the client role comes from
-- an approved request (set_account_status, admin_decide_casting_agent_application).
do $$
begin
  if to_regclass('public.user_roles') is not null
     and (select count(*) from pg_policy pol
          where pol.polrelid = 'public.user_roles'::regclass
            and pol.polname in ('Users can create own user role', 'Users can update own user role')) = 2 then
    drop policy if exists "Users can create own non-admin role" on public.user_roles;
    drop policy if exists "Users can update own non-admin role" on public.user_roles;
  end if;
end;
$$;

-- A response to a casting is read by its owner and by an admin.
do $$
begin
  if to_regclass('public.casting_responses') is not null
     and (select count(*) from pg_policy pol
          where pol.polrelid = 'public.casting_responses'::regclass
            and pol.polcmd = 'r'
            and pol.polname in ('casting_responses_select_admin', 'casting_responses_select_own')) = 2 then
    drop policy if exists "casting_responses_select_all_authenticated" on public.casting_responses;
  end if;
end;
$$;

notify pgrst, 'reload schema';

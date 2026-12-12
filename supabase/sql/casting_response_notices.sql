-- Optional. Requires push_notifications.sql, casting_response_workflow.sql
-- and account_public_roles.sql. Check live triggers for duplicate delivery first.
-- Do not run during a status backfill. No names or staff notes on lock screens.
begin;

create or replace function public.notify_casting_response_decision()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  recipient uuid;
  notice_type text;
begin
  if new.status is null or new.status not in
    ('invited', 'callback', 'shortlist', 'approved', 'reserve', 'rejected') then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.status is not distinct from new.status then
    return new;
  end if;
  if auth.uid() is null or auth.uid() = new.user_id then
    return new;
  end if;
  if public.current_user_is_admin() is not true and
     (new.status <> 'invited' or public.current_user_can_create_selections() is not true) then
    return new;
  end if;
  select p.user_id into recipient
    from public.profiles p where p.id = new.profile_id and p.user_id = new.user_id;
  if recipient is null then
    return new;
  end if;
  notice_type := case new.status
    when 'invited' then 'casting_invitation'
    when 'callback' then 'casting_callback'
    else 'casting_decision' end;
  perform public.enqueue_app_notification(
    recipient,
    case new.status
      when 'invited' then 'Приглашение на кастинг'
      when 'callback' then 'Приглашение на пробы'
      else 'Новый статус отклика' end,
    'Откройте кастинг, чтобы посмотреть решение по анкете.',
    '/castings?casting=' || new.casting_id::text || '&profile=' || new.profile_id::text,
    notice_type,
    jsonb_build_object('casting_id', new.casting_id, 'profile_id', new.profile_id,
                       'status', new.status)
  );
  return new;
end;
$$;

revoke all on function public.notify_casting_response_decision() from public;
drop trigger if exists casting_response_decision_notice on public.casting_responses;
create trigger casting_response_decision_notice
  after insert or update of status on public.casting_responses
  for each row execute function public.notify_casting_response_decision();

commit;

-- Exclusive assignment of support tickets to one staff member.
-- Apply after support_center_mvp.sql, support_admin_inbox.sql,
-- support_user_replies.sql and support_unread_messages.sql.

create or replace function public.claim_support_ticket(p_ticket_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_claimed_id uuid;
begin
  if v_user_id is null or not public.current_user_is_support_staff() then
    raise exception 'Access denied';
  end if;

  update public.support_tickets
  set assigned_to = v_user_id,
      status = case when status = 'queued_for_admin' then 'in_progress' else status end,
      updated_at = now()
  where id = p_ticket_id
    and (assigned_to is null or assigned_to = v_user_id)
  returning id into v_claimed_id;

  return v_claimed_id is not null;
end;
$$;

revoke all on function public.claim_support_ticket(uuid) from public;
grant execute on function public.claim_support_ticket(uuid) to authenticated;
-- On Supabase a new function is also granted to anon directly, so revoking
-- from public alone leaves the guest able to call it. A plain test database
-- may have no such role.
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on function public.claim_support_ticket(uuid) from anon;
  end if;
end;
$$;

-- A public reply may only be sent by the assigned staff member.
drop policy if exists "Support staff can add messages" on public.support_messages;
drop policy if exists "Assigned support staff can add messages" on public.support_messages;
create policy "Assigned support staff can add messages"
  on public.support_messages for insert
  with check (
    public.current_user_is_support_staff()
    and author_id = auth.uid()
    and author_kind in ('admin', 'system')
    and exists (
      select 1
      from public.support_tickets t
      where t.id = ticket_id
        and t.assigned_to = auth.uid()
    )
  );

-- Notifications. A new ticket, and a follow-up in a ticket nobody has taken,
-- are announced to every staff member as before: notify_support_ticket_created()
-- from support_admin_inbox.sql stays as it is. Once a ticket is taken, the
-- user's follow-up is delivered to the assigned staff member only.
create or replace function public.handle_support_user_reply()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ticket public.support_tickets%rowtype;
  v_staff record;
  v_message_count bigint;
begin
  if new.author_kind <> 'user' or new.is_internal then
    return new;
  end if;

  select * into v_ticket from public.support_tickets where id = new.ticket_id;
  if v_ticket.id is null then return new; end if;

  select count(*) into v_message_count
  from public.support_messages
  where ticket_id = new.ticket_id;

  -- The first message is already covered by the new-ticket notification.
  if v_message_count = 1 then return new; end if;

  update public.support_tickets
  set status = 'queued_for_admin', resolved_at = null, closed_at = null, updated_at = now()
  where id = new.ticket_id;

  if to_regprocedure('public.enqueue_app_notification(uuid,text,text,text,text,jsonb)') is not null then
    for v_staff in
      select distinct ur.user_id
      from public.user_roles ur
      where ur.role in ('admin', 'moderator', 'support')
        and ur.user_id <> v_ticket.user_id
        and (v_ticket.assigned_to is null or ur.user_id = v_ticket.assigned_to)
    loop
      perform public.enqueue_app_notification(
        v_staff.user_id,
        'Новый ответ в поддержке',
        left(new.body, 220),
        '/admin_support',
        'support_user_reply',
        jsonb_build_object(
          'ticket_id', new.ticket_id,
          'send_email', true,
          'email_subject', 'PK Management: новый ответ пользователя'
        )
      );
    end loop;
  end if;

  return new;
end;
$$;

-- Queue unread items are visible to everyone until claimed. After claiming,
-- only the assigned staff member receives the unread counter.
create or replace function public.support_unread_counts()
returns table(ticket_id uuid, unread_count bigint)
language sql
stable
security definer
set search_path = public
as $$
  with viewer as (
    select auth.uid() as user_id, public.current_user_is_support_staff() as is_staff
  )
  select m.ticket_id, count(*)::bigint
  from public.support_messages m
  join public.support_tickets t on t.id = m.ticket_id
  cross join viewer v
  where v.user_id is not null
    and m.author_id is distinct from v.user_id
    and (
      (v.is_staff and m.author_kind = 'user'
        and (t.assigned_to is null or t.assigned_to = v.user_id))
      or
      (not v.is_staff and t.user_id = v.user_id
        and m.author_kind in ('admin', 'bot', 'system'))
    )
    and not exists (
      select 1 from public.support_message_reads r
      where r.message_id = m.id and r.user_id = v.user_id
    )
  group by m.ticket_id;
$$;

revoke all on function public.support_unread_counts() from public;
grant execute on function public.support_unread_counts() to authenticated;
-- On Supabase a new function is also granted to anon directly, so revoking
-- from public alone leaves the guest able to call it. A plain test database
-- may have no such role.
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on function public.support_unread_counts() from anon;
  end if;
end;
$$;

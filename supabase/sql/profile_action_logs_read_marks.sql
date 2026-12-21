-- The action journal: read marks for chat messages, and who may change a row.
-- Apply after profile_action_logs.sql and profile_action_logs_admin_only.sql.
-- Safe to run more than once.
--
-- The journal is readable by admins only. The app used to mark the entries
-- about a chat's messages as read with a direct update made by the reader,
-- and a direct update needs the rows to be readable, so for an ordinary
-- account it matched nothing. The reader now calls the function below.
--
-- A row of the journal is changed by the server's own functions and by an
-- admin. The rule that let the two sides of an entry update it is replaced:
-- it covered every column, not only the read mark.

create or replace function public.mark_chat_action_logs_read(p_chat_id text)
returns integer
language plpgsql
security definer
set search_path = public
as $mark_chat_action_logs_read$
declare
  v_user uuid := auth.uid();
  v_chat text := btrim(coalesce(p_chat_id, ''));
  v_count integer := 0;
begin
  if v_user is null or v_chat = '' then
    return 0;
  end if;

  -- Only the entries addressed to the caller: messages of this chat that
  -- somebody else sent to them and that are not marked yet.
  update public.profile_action_logs
  set status = 'read',
      read_at = coalesce(read_at, now()),
      status_updated_at = now()
  where related_table = 'selection_chat_messages'
    and related_text = v_chat
    and target_user_id = v_user
    and actor_user_id is distinct from v_user
    and status in ('created', 'sent', 'delivered');
  get diagnostics v_count = row_count;

  return v_count;
end;
$mark_chat_action_logs_read$;

revoke all on function public.mark_chat_action_logs_read(text) from public;
revoke all on function public.mark_chat_action_logs_read(text) from anon;
grant execute on function public.mark_chat_action_logs_read(text) to authenticated;

drop policy if exists "Participants can update profile action read state"
  on public.profile_action_logs;
drop policy if exists "Admins can update profile action logs"
  on public.profile_action_logs;
create policy "Admins can update profile action logs"
  on public.profile_action_logs
  for update
  to authenticated
  using (public.current_user_is_admin())
  with check (public.current_user_is_admin());

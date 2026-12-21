-- Deleting from the admin "Selection" screen: selections and castings by id.
-- The app calls it from the bulk delete (selection_admin_page.dart).
-- The text is the one that works on the hosted project (read on 21.12.2026);
-- the file brings it into the repository so that a database built from the
-- project files has it too. Safe to run more than once.
--
-- One call is one transaction: either everything named is deleted or nothing.
-- What refers to a deleted row goes with it by the tables' own links: the
-- items, chats, client feedback, access tokens and private details of a
-- selection; the responses, their history, chats and feed disclosures of a
-- casting. A post keeps living without its casting. An id that is not there
-- is skipped without an error.

create or replace function public.admin_delete_selection_entities(
  p_selection_ids uuid[] default '{}'::uuid[],
  p_casting_ids uuid[] default '{}'::uuid[]
)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if auth.uid() is null then
    raise exception 'not_authenticated';
  end if;

  if not exists (
    select 1
    from public.user_roles
    where lower(role) = 'admin'
      and (
        user_id::text = auth.uid()::text
        or user_id::text = coalesce(auth.jwt() ->> 'email', '')
      )
  ) then
    raise exception 'not_allowed';
  end if;

  delete from public.selection_items
  where selection_id = any(coalesce(p_selection_ids, '{}'::uuid[]));

  delete from public.selections
  where id = any(coalesce(p_selection_ids, '{}'::uuid[]));

  delete from public.casting_responses
  where casting_id = any(coalesce(p_casting_ids, '{}'::uuid[]));

  delete from public.castings
  where id = any(coalesce(p_casting_ids, '{}'::uuid[]));
end;
$function$;

grant execute on function public.admin_delete_selection_entities(uuid[], uuid[]) to authenticated;

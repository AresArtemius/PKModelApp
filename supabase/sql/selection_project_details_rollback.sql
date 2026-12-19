-- Undo for selection_project_details.sql. Run only if that change has to be
-- taken back, and only after the app version that calls
-- create_selection_project() is no longer published: that version falls back
-- to create_selection_with_items() and then tells the agent that the project
-- details were not saved.
--
-- IMPORTANT: this puts client and budget back into public.selections, where
-- anyone who can open a published selection can read them again.
--
-- Nothing is lost: the values are copied back before the private table goes.

drop trigger if exists move_selection_private_details on public.selections;
drop function if exists public.move_selection_private_details();

do $$
begin
  if to_regclass('public.selection_private_details') is not null then
    update public.selections s
    set client_name = nullif(d.client_name, ''),
        budget = nullif(d.budget, '')
    from public.selection_private_details d
    where d.selection_id = s.id;
  end if;
end;
$$;

drop function if exists public.create_selection_project(
  text, uuid[], boolean, text, text, text, text, text, text, text, uuid
);
drop function if exists public.get_selection_manager_contact(uuid);

drop table if exists public.selection_private_details;

drop index if exists public.selections_owner_request_key;
alter table public.selections drop column if exists client_request_id;

notify pgrst, 'reload schema';

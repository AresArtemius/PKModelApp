-- Disposable local PostgreSQL only. No customer data.
-- Run after tests/selection_project_details_cases.sql and
-- sql/selection_project_details_rollback.sql.
do $$
begin
  if to_regclass('public.selection_private_details') is not null then
    raise exception 'CASE FAILED: the private table is still there';
  end if;
  if to_regprocedure(
    'public.create_selection_project(text, uuid[], boolean, text, text, text, text, text, text, text, uuid)'
  ) is not null then
    raise exception 'CASE FAILED: the new function is still there';
  end if;
  if (select client_name || '|' || budget from public.selections
      where id = '00000000-0000-4000-8000-00000000e009')
     is distinct from 'Legacy Client|NEW-BUDGET' then
    raise exception 'CASE FAILED: values were not copied back';
  end if;
  if (select client_name || '|' || budget from public.selections
      where title = 'Fixture project')
     is distinct from 'Fixture Client|FIXTURE-BUDGET' then
    raise exception 'CASE FAILED: values of a new-style selection were lost';
  end if;
  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'selections'
      and column_name = 'client_request_id'
  ) then
    raise exception 'CASE FAILED: the request id column is still there';
  end if;
end;
$$;
-- The old way still works after the rollback.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000d4', true);
select set_config('test.agent', 'yes', true);
select set_config('test.admin', 'yes', true);  -- no plan limit for this check
select public.create_selection_with_items(
  'After rollback', array['00000000-0000-4000-8000-00000000f001']::uuid[],
  false, '');
commit;
select 'selection project details rollback cases passed' as result;

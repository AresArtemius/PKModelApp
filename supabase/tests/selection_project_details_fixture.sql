-- Disposable local PostgreSQL only. No customer data.
-- State of the database right before sql/selection_project_details.sql is
-- applied: accounts, profiles and one published selection that still keeps
-- client and budget in the shared row, the way it is stored today.
insert into auth.users(id) values
  ('00000000-0000-4000-8000-0000000000a1'),  -- agent on the free plan
  ('00000000-0000-4000-8000-0000000000b2'),  -- another signed-in account
  ('00000000-0000-4000-8000-0000000000c3'),  -- model who is in the selection
  ('00000000-0000-4000-8000-0000000000d4');  -- second agent
insert into public.profiles(id, user_id, full_name) values
  ('00000000-0000-4000-8000-00000000f001',
   '00000000-0000-4000-8000-0000000000c3', 'Fixture Model One'),
  ('00000000-0000-4000-8000-00000000f002', null, 'Fixture Model Two');
insert into public.profiles(id, full_name)
select ('00000000-0000-4000-8000-0000000010' || lpad(n::text, 2, '0'))::uuid,
       'Fixture Model ' || n
from generate_series(1, 11) n;


insert into public.selections(
  id, title, created_by, client_name, brand_name, budget, is_public
) values (
  '00000000-0000-4000-8000-00000000e000', 'Stored before the change',
  '00000000-0000-4000-8000-0000000000d4', 'Stored Client', 'Stored Brand',
  'STORED-BUDGET', true
);

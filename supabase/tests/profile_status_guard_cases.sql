-- Disposable local PostgreSQL only. No customer data.
-- Run after profile_status_guard_fixture.sql and
-- sql/profile_status_guard.sql (twice).
--
-- Every action runs under the role a real caller has (authenticated), never
-- as the database owner, unless the case is about a server job. A failed
-- expectation raises and stops the run.
insert into auth.users(id) values
  ('00000000-0000-4000-8000-0000000000a1'),  -- owner
  ('00000000-0000-4000-8000-0000000000b2'),  -- moderator
  ('00000000-0000-4000-8000-0000000000c3');  -- another account
insert into public.user_roles(user_id, role) values
  ('00000000-0000-4000-8000-0000000000b2', 'admin');
insert into public.profiles(id, user_id, full_name, status) values
  ('00000000-0000-4000-8000-00000000d001', '00000000-0000-4000-8000-0000000000a1', 'draft one', 'draft'),
  ('00000000-0000-4000-8000-00000000d002', '00000000-0000-4000-8000-0000000000a1', 'rejected one', 'rejected'),
  ('00000000-0000-4000-8000-00000000d003', '00000000-0000-4000-8000-0000000000a1', 'approved one', 'approved'),
  ('00000000-0000-4000-8000-00000000d004', '00000000-0000-4000-8000-0000000000a1', 'pending one', 'pending');

create or replace function public.case_expect(p_ok boolean, p_name text)
returns void language plpgsql as $$
begin
  if p_ok is not true then
    raise exception 'CASE FAILED: %', p_name;
  end if;
end;
$$;

create or replace function public.case_status(p_id text)
returns text language sql security definer set row_security = off as $$
  select status::text from public.profiles where id = p_id::uuid
$$;

-- 0. What the script leaves installed.
select public.case_expect(
  (select count(*) = 1 from pg_trigger t
   where t.tgrelid = 'public.profiles'::regclass and not t.tgisinternal
     and t.tgname = 'profiles_guard_status' and t.tgenabled <> 'D'
     and t.tgtype & 2 = 2 and t.tgtype & 4 = 4 and t.tgtype & 16 = 16),
  '0a one enabled trigger before insert and update');
select public.case_expect(
  (select not p.prosecdef from pg_proc p
   where p.oid = 'public.guard_profile_status()'::regprocedure),
  '0b the guard runs with the rights of the write itself');

-- 1. The owner's ordinary writes pass unchanged.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
update public.profiles set status = 'pending', full_name = 'draft sent'
  where id = '00000000-0000-4000-8000-00000000d001';
update public.profiles set status = 'pending'
  where id = '00000000-0000-4000-8000-00000000d002';
update public.profiles set status = 'approved', full_name = 'approved edited'
  where id = '00000000-0000-4000-8000-00000000d003';
insert into public.profiles(id, user_id, full_name, status) values
  ('00000000-0000-4000-8000-00000000d005', '00000000-0000-4000-8000-0000000000a1', 'new sent', 'pending'),
  ('00000000-0000-4000-8000-00000000d006', '00000000-0000-4000-8000-0000000000a1', 'new draft', 'draft');
commit;
select public.case_expect(
  public.case_status('00000000-0000-4000-8000-00000000d001') = 'pending'
  and (select full_name = 'draft sent' from public.profiles
       where id = '00000000-0000-4000-8000-00000000d001'),
  '1a a draft is sent for review');
select public.case_expect(
  public.case_status('00000000-0000-4000-8000-00000000d002') = 'pending',
  '1b a rejected profile is sent again');
select public.case_expect(
  public.case_status('00000000-0000-4000-8000-00000000d003') = 'approved'
  and (select full_name = 'approved edited' from public.profiles
       where id = '00000000-0000-4000-8000-00000000d003'),
  '1c an approved profile stays approved while it is edited');
select public.case_expect(
  public.case_status('00000000-0000-4000-8000-00000000d005') = 'pending'
  and public.case_status('00000000-0000-4000-8000-00000000d006') = 'draft',
  '1d new profiles keep the status they were created with');

-- 2. The owner's write does not approve a profile.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
update public.profiles set status = 'approved', full_name = 'pending edited'
  where id = '00000000-0000-4000-8000-00000000d004';
update public.profiles set status = 'approved'
  where id = '00000000-0000-4000-8000-00000000d006';
insert into public.profiles(id, user_id, full_name, status) values
  ('00000000-0000-4000-8000-00000000d007', '00000000-0000-4000-8000-0000000000a1', 'new approved', 'approved');
commit;
select public.case_expect(
  public.case_status('00000000-0000-4000-8000-00000000d004') = 'pending'
  and (select full_name = 'pending edited' from public.profiles
       where id = '00000000-0000-4000-8000-00000000d004'),
  '2a a profile under review stays under review; the rest of the write is saved');
select public.case_expect(
  public.case_status('00000000-0000-4000-8000-00000000d006') = 'draft',
  '2b a draft stays a draft');
select public.case_expect(
  public.case_status('00000000-0000-4000-8000-00000000d007') = 'pending',
  '2c a new profile created as approved goes to review');

-- 3. An approved profile taken down by a moderator is not put back by its owner.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000b2', true);
update public.profiles set status = 'rejected', moderation_comment = 'replace the photo'
  where id = '00000000-0000-4000-8000-00000000d003';
commit;
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
update public.profiles set status = 'approved'
  where id = '00000000-0000-4000-8000-00000000d003';
commit;
select public.case_expect(
  public.case_status('00000000-0000-4000-8000-00000000d003') = 'rejected',
  '3a the moderator''s decision stays');

-- 4. Moderation keeps working: a direct write and the server function.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000b2', true);
update public.profiles set status = 'approved'
  where id = '00000000-0000-4000-8000-00000000d001';
select count(*) from public.admin_publish_profile('00000000-0000-4000-8000-00000000d004');
commit;
select public.case_expect(
  public.case_status('00000000-0000-4000-8000-00000000d001') = 'approved',
  '4a a moderator approves with a direct write');
select public.case_expect(
  public.case_status('00000000-0000-4000-8000-00000000d004') = 'approved',
  '4b a moderator approves through the server function');

-- 5. The owner's call of the server functions: review yes, publishing no.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
select public.submit_profile_for_review('00000000-0000-4000-8000-00000000d006');
commit;
select public.case_expect(
  public.case_status('00000000-0000-4000-8000-00000000d006') = 'pending',
  '5a the owner sends a draft for review through the server function');
do $$
begin
  set local role authenticated;
  perform set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
  begin
    perform public.admin_publish_profile('00000000-0000-4000-8000-00000000d006');
    reset role;
    raise exception 'CASE FAILED: 5b the owner published a profile';
  exception when others then
    reset role;
    if sqlerrm not ilike '%Only admins can publish profiles%' then
      raise;
    end if;
  end;
end;
$$;
select public.case_expect(
  public.case_status('00000000-0000-4000-8000-00000000d006') = 'pending',
  '5b the publishing function still refuses the owner');

-- 6. A server job that runs as the service role is not limited.
begin;
set local role service_role;
update public.profiles set status = 'approved'
  where id = '00000000-0000-4000-8000-00000000d007';
commit;
select public.case_expect(
  public.case_status('00000000-0000-4000-8000-00000000d007') = 'approved',
  '6a a service write approves a profile');

-- 7. Another account still cannot touch a profile that is not its own.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000c3', true);
update public.profiles set status = 'approved', full_name = 'taken over'
  where id = '00000000-0000-4000-8000-00000000d002';
commit;
select public.case_expect(
  public.case_status('00000000-0000-4000-8000-00000000d002') = 'pending'
  and (select full_name = 'rejected one' from public.profiles
       where id = '00000000-0000-4000-8000-00000000d002'),
  '7a an outsider changes nothing');

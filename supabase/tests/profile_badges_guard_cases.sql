-- Disposable local PostgreSQL only. No customer data.
-- Run after profile_status_guard_cases.sql (it creates the accounts and the
-- helper case_expect) and sql/profile_badges_guard.sql (twice).
--
-- Every action runs under the role a real caller has (authenticated), never
-- as the database owner, unless the case is about a server job. A failed
-- expectation raises and stops the run.
insert into public.profiles(id, user_id, full_name, status) values
  ('00000000-0000-4000-8000-00000000b001', '00000000-0000-4000-8000-0000000000a1', 'plain', 'approved'),
  ('00000000-0000-4000-8000-00000000b002', '00000000-0000-4000-8000-0000000000a1', 'marked', 'approved');
-- The moderator verifies the second profile; the paid mark is set by the server.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000b2', true);
select public.admin_set_profile_verification('00000000-0000-4000-8000-00000000b002', true);
commit;
update public.profiles set is_pro = true, pro_until = '2030-01-01T00:00:00Z'
  where id = '00000000-0000-4000-8000-00000000b002';

create or replace function public.case_marks(p_id text)
returns text language sql security definer set row_security = off as $$
  select concat_ws(' ', is_verified, verification_status, verified_at is not null,
                   verified_by, is_pro, pro_until is not null)
  from public.profiles where id = p_id::uuid
$$;

-- 0. What the script leaves installed, and the starting point.
select public.case_expect(
  (select count(*) = 1 from pg_trigger t
   where t.tgrelid = 'public.profiles'::regclass and not t.tgisinternal
     and t.tgname = 'profiles_guard_badges' and t.tgenabled <> 'D'
     and t.tgtype & 2 = 2 and t.tgtype & 4 = 4 and t.tgtype & 16 = 16),
  '0a one enabled trigger before insert and update');
select public.case_expect(
  (select not p.prosecdef from pg_proc p
   where p.oid = 'public.guard_profile_badges()'::regprocedure),
  '0b the guard runs with the rights of the write itself');
select public.case_expect(
  public.case_marks('00000000-0000-4000-8000-00000000b002')
    = 't verified t 00000000-0000-4000-8000-0000000000b2 t t',
  '0c the moderator''s function and a server write set the marks');
select public.case_expect(
  public.case_marks('00000000-0000-4000-8000-00000000b001') = 'f none f f f',
  '0d a profile starts without marks');

-- 1. The owner's ordinary writes pass: an edit and a request for verification.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
update public.profiles set full_name = 'marked edited'
  where id = '00000000-0000-4000-8000-00000000b002';
update public.profiles
  set verification_status = 'pending', verification_requested_at = now()
  where id = '00000000-0000-4000-8000-00000000b001';
commit;
select public.case_expect(
  public.case_marks('00000000-0000-4000-8000-00000000b002')
    = 't verified t 00000000-0000-4000-8000-0000000000b2 t t'
  and (select full_name = 'marked edited' from public.profiles
       where id = '00000000-0000-4000-8000-00000000b002'),
  '1a an edit keeps the marks the profile has');
select public.case_expect(
  public.case_marks('00000000-0000-4000-8000-00000000b001') = 'f pending f f f'
  and (select verification_requested_at is not null from public.profiles
       where id = '00000000-0000-4000-8000-00000000b001'),
  '1b the owner asks for verification');

-- 2. The owner's write does not set the marks.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
update public.profiles
  set is_verified = true, verification_status = 'verified', verified_at = now(),
      verified_by = '00000000-0000-4000-8000-0000000000a1',
      is_pro = true, pro_until = '2031-01-01T00:00:00Z', full_name = 'plain edited'
  where id = '00000000-0000-4000-8000-00000000b001';
insert into public.profiles(id, user_id, full_name, status, is_verified,
    verification_status, verified_at, verified_by, is_pro, pro_until) values
  ('00000000-0000-4000-8000-00000000b003', '00000000-0000-4000-8000-0000000000a1',
   'new marked', 'pending', true, 'verified', now(),
   '00000000-0000-4000-8000-0000000000a1', true, '2031-01-01T00:00:00Z'),
  ('00000000-0000-4000-8000-00000000b004', '00000000-0000-4000-8000-0000000000a1',
   'new asking', 'pending', false, 'pending', null, null, false, null);
commit;
select public.case_expect(
  public.case_marks('00000000-0000-4000-8000-00000000b001') = 'f pending f f f'
  and (select full_name = 'plain edited' from public.profiles
       where id = '00000000-0000-4000-8000-00000000b001'),
  '2a the marks stay as they were; the rest of the write is saved');
select public.case_expect(
  public.case_marks('00000000-0000-4000-8000-00000000b003') = 'f none f f f',
  '2b a new profile created with marks gets none');
select public.case_expect(
  public.case_marks('00000000-0000-4000-8000-00000000b004') = 'f pending f f f',
  '2c a new profile may ask for verification at once');

-- 3. The owner does not undo or extend what moderation and the server set.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
update public.profiles
  set is_verified = false, verification_status = 'pending', verified_at = null,
      verified_by = null, is_pro = false, pro_until = null
  where id = '00000000-0000-4000-8000-00000000b002';
commit;
select public.case_expect(
  public.case_marks('00000000-0000-4000-8000-00000000b002')
    = 't verified t 00000000-0000-4000-8000-0000000000b2 t t',
  '3a a verified, paid profile keeps its marks');
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
update public.profiles set verification_status = 'rejected'
  where id = '00000000-0000-4000-8000-00000000b001';
commit;
select public.case_expect(
  public.case_marks('00000000-0000-4000-8000-00000000b001') = 'f pending f f f',
  '3b the owner cannot write a moderator''s answer');

-- 4. Moderation keeps working: the server function and a direct write.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000b2', true);
select public.admin_set_profile_verification('00000000-0000-4000-8000-00000000b001', true);
update public.profiles set is_pro = true, pro_until = '2030-06-01T00:00:00Z'
  where id = '00000000-0000-4000-8000-00000000b004';
select public.admin_set_profile_verification('00000000-0000-4000-8000-00000000b002', false);
commit;
select public.case_expect(
  public.case_marks('00000000-0000-4000-8000-00000000b001')
    = 't verified t 00000000-0000-4000-8000-0000000000b2 f f',
  '4a a moderator verifies through the server function');
select public.case_expect(
  public.case_marks('00000000-0000-4000-8000-00000000b004') = 'f pending f t t',
  '4b a moderator sets the paid mark with a direct write');
select public.case_expect(
  public.case_marks('00000000-0000-4000-8000-00000000b002') = 'f rejected f t t',
  '4c a moderator takes verification back');

-- 5. After a refusal the owner may ask again; the verifying function still
--    refuses the owner.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
update public.profiles set verification_status = 'pending'
  where id = '00000000-0000-4000-8000-00000000b002';
commit;
select public.case_expect(
  public.case_marks('00000000-0000-4000-8000-00000000b002') = 'f pending f t t',
  '5a the owner asks again after a refusal');
do $$
begin
  set local role authenticated;
  perform set_config('test.uid', '00000000-0000-4000-8000-0000000000a1', true);
  begin
    perform public.admin_set_profile_verification('00000000-0000-4000-8000-00000000b003', true);
    reset role;
    raise exception 'CASE FAILED: 5b the owner verified a profile';
  exception when others then
    reset role;
    if sqlerrm not ilike '%Only admins can verify profiles%' then
      raise;
    end if;
  end;
end;
$$;
select public.case_expect(
  public.case_marks('00000000-0000-4000-8000-00000000b003') = 'f none f f f',
  '5b the verifying function still refuses the owner');

-- 6. A server job that runs as the service role is not limited.
begin;
set local role service_role;
update public.profiles set is_pro = true, pro_until = '2030-01-01T00:00:00Z',
    is_verified = true, verification_status = 'verified'
  where id = '00000000-0000-4000-8000-00000000b003';
commit;
select public.case_expect(
  public.case_marks('00000000-0000-4000-8000-00000000b003') = 't verified f t t',
  '6a a service write sets the marks');

-- 7. Another account still cannot touch a profile that is not its own.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-0000000000c3', true);
update public.profiles set is_pro = false, is_verified = false, full_name = 'taken over'
  where id = '00000000-0000-4000-8000-00000000b003';
commit;
select public.case_expect(
  public.case_marks('00000000-0000-4000-8000-00000000b003') = 't verified f t t'
  and (select full_name = 'new marked' from public.profiles
       where id = '00000000-0000-4000-8000-00000000b003'),
  '7a an outsider changes nothing');

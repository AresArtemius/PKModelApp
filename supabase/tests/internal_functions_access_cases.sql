-- Disposable local PostgreSQL only. No customer data.
-- Who may call the functions meant for the server itself, what name a
-- notification shows, who may write a role and who reads casting responses.
-- Self-contained: run this file's fixture part, then
-- sql/internal_functions_access.sql (twice), then the cases. The runner
-- splits the file at the line "-- CASES".
--
-- The fixture stands in for the state the script is applied to: functions with
-- the real signatures and no caller check, callable by everyone, and the old
-- rules next to the current ones.
create schema if not exists auth;
create schema vault;
create schema net;
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role; end if;
end;
$$;
create table auth.users (id uuid primary key, email text);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('test.uid', true), '')::uuid
$$;
grant usage on schema auth to anon, authenticated, service_role;

create table public.user_roles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'user'
);
create function public.current_user_is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.user_roles
                 where user_id = auth.uid() and lower(role) = 'admin')
$$;
alter table public.user_roles enable row level security;
create policy "Users can view own role" on public.user_roles for select to authenticated
  using (user_id::text = auth.uid()::text or public.current_user_is_admin());
create policy "Users can create own user role" on public.user_roles for insert to authenticated
  with check (user_id::text = auth.uid()::text and lower(role) = 'user');
create policy "Users can update own user role" on public.user_roles for update to authenticated
  using (user_id::text = auth.uid()::text)
  with check (user_id::text = auth.uid()::text and lower(role) = 'user');
-- The old pair, as it was left on the server.
create policy "Users can create own non-admin role" on public.user_roles for insert to authenticated
  with check (user_id::text = auth.uid()::text and lower(role) = any (array['user', 'casting_agent']));
create policy "Users can update own non-admin role" on public.user_roles for update to authenticated
  using (user_id::text = auth.uid()::text)
  with check (user_id::text = auth.uid()::text and lower(role) = any (array['user', 'casting_agent']));

create table public.user_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  full_name text,
  company_name text,
  account_tag text
);
create table public.app_notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid,
  title text,
  body text,
  route text
);
create table public.admin_task_assignments (
  target_table text not null,
  target_id text not null,
  unique (target_table, target_id)
);
create table public.profile_action_logs (
  id uuid primary key,
  status text not null default 'created'
);
create table public.fixture_orders (
  provider_payment_id text primary key,
  status text not null default 'pending'
);
create table public.fixture_http (
  n bigint generated always as identity primary key,
  headers jsonb
);
create table public.likes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid,
  post_owner uuid
);
create table public.casting_responses (
  id uuid primary key default gen_random_uuid(),
  user_id uuid,
  status text,
  admin_note text
);
alter table public.casting_responses enable row level security;
create policy "casting_responses_select_admin" on public.casting_responses for select to authenticated
  using (public.current_user_is_admin() or auth.uid() = user_id);
create policy "casting_responses_select_own" on public.casting_responses for select to authenticated
  using (auth.uid() = user_id);
create policy "casting_responses_select_all_authenticated" on public.casting_responses for select to authenticated
  using (true);

-- Stand-ins for the secret store and for the database's outgoing requests.
create table vault.decrypted_secrets (name text, decrypted_secret text);
insert into vault.decrypted_secrets values ('send_notifications_service_role_key', 'local-placeholder');
create function net.http_post(url text, headers jsonb, body jsonb, timeout_milliseconds integer)
returns bigint language plpgsql security definer set search_path = public as $$
begin
  insert into public.fixture_http(headers) values (headers);
  return 1;
end;
$$;

create function public.send_notifications_worker_auth_headers() returns jsonb
language plpgsql security definer set search_path = public, vault as $$
declare
  service_role_key text;
begin
  select decrypted_secret into service_role_key
  from vault.decrypted_secrets
  where name = 'send_notifications_service_role_key' limit 1;
  return jsonb_build_object('Authorization', 'Bearer ' || service_role_key);
end;
$$;
create function public.invoke_send_notifications_worker() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform net.http_post(
    url := 'https://example.invalid/functions/v1/send-notifications',
    headers := public.send_notifications_worker_auth_headers(),
    body := jsonb_build_object('record', to_jsonb(new)),
    timeout_milliseconds := 10);
  return new;
exception when others then
  return new;
end;
$$;
create trigger app_notifications_send_worker_after_insert
  after insert on public.app_notifications
  for each row execute function public.invoke_send_notifications_worker();

create function public.apply_yookassa_profile_payment_succeeded(
  p_provider_payment_id text, p_provider_payload jsonb default '{}'::jsonb)
returns uuid language plpgsql security definer set search_path = public as $$
begin
  update public.fixture_orders set status = 'succeeded'
  where provider_payment_id = p_provider_payment_id;
  return gen_random_uuid();
end;
$$;
create function public.mark_yookassa_profile_payment_canceled(
  p_provider_payment_id text, p_provider_payload jsonb default '{}'::jsonb)
returns void language plpgsql security definer set search_path = public as $$
begin
  update public.fixture_orders set status = 'canceled'
  where provider_payment_id = p_provider_payment_id;
end;
$$;
create function public.create_app_notification(
  p_user_id uuid, p_title text, p_body text default '', p_route text default '')
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_id uuid;
begin
  insert into public.app_notifications(user_id, title, body, route)
  values (p_user_id, coalesce(p_title, ''), coalesce(p_body, ''), coalesce(p_route, ''))
  returning id into v_id;
  return v_id;
end;
$$;
create function public.consume_telegram_support_link_code(
  p_code text, p_chat_id bigint, p_telegram_user_id bigint, p_username text default null)
returns uuid language sql security definer set search_path = public as $$
  select null::uuid
$$;
create function public.mark_app_notification_push_attempt(p_notification_id uuid)
returns void language sql security definer set search_path = public as $$
  update public.app_notifications set body = body where id = p_notification_id
$$;
create function public.mark_app_notification_email_status(
  p_notification_id uuid, p_status text, p_error text default null)
returns void language sql security definer set search_path = public as $$
  update public.app_notifications set body = body where id = p_notification_id
$$;
create function public.ensure_admin_task_assignment(
  p_target_table text, p_target_id text, p_priority text, p_due_interval interval)
returns void language plpgsql security definer set search_path = public as $$
begin
  insert into public.admin_task_assignments(target_table, target_id)
  values (p_target_table, p_target_id)
  on conflict (target_table, target_id) do nothing;
end;
$$;
create function public.set_profile_action_delivery_status(
  p_action_log_id uuid, p_channel text, p_status text, p_error text default null)
returns void language sql security definer set search_path = public as $$
  update public.profile_action_logs set status = p_status where id = p_action_log_id
$$;
-- The name function as it stood: the whole address for an empty account.
create function public.feed_actor_name(p_user_id uuid) returns text
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select coalesce(nullif(btrim(up.full_name), ''), nullif(btrim(up.company_name), ''),
                     case when nullif(btrim(up.account_tag), '') is not null then '@' || up.account_tag end)
     from public.user_profiles up where up.user_id = p_user_id limit 1),
    (select u.email from auth.users u where u.id = p_user_id),
    'Кто-то');
$$;
-- A trigger of the database itself: it runs with its owner's rights.
create function public.feed_notify_like() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform public.create_app_notification(
    new.post_owner, public.feed_actor_name(new.user_id) || ' оценил(а) ваш пост', '', '/feed');
  perform public.ensure_admin_task_assignment('likes', new.id::text, 'normal', null);
  return new;
end;
$$;
create trigger likes_notify after insert on public.likes
  for each row execute function public.feed_notify_like();

grant usage on schema public to anon, authenticated, service_role;
grant all on all tables in schema public to anon, authenticated, service_role;
grant usage, select on all sequences in schema public to anon, authenticated, service_role;
grant execute on all functions in schema public to anon, authenticated, service_role;

-- CASES
-- The helpers and accounts are committed first: every scenario below runs in
-- its own transaction and is rolled back.
begin;
create or replace function public.case_expect(p_ok boolean, p_name text)
returns void language plpgsql as $$
begin
  if p_ok is not true then
    raise exception 'CASE FAILED: %', p_name;
  end if;
end;
$$;
create or replace function public.case_refused(p_sql text, p_reason text)
returns boolean language plpgsql as $$
begin
  execute p_sql;
  return false;
exception when others then
  if sqlerrm ilike '%' || p_reason || '%' then
    return true;
  end if;
  raise exception 'CASE FAILED: refused for another reason: %', sqlerrm;
end;
$$;
grant execute on function public.case_expect(boolean, text) to anon, authenticated, service_role;
grant execute on function public.case_refused(text, text) to anon, authenticated, service_role;

insert into auth.users(id, email) values
  ('00000000-0000-4000-8000-000000000001', 'admin@example.invalid'),
  ('00000000-0000-4000-8000-000000000020', 'ivan.petrov@example.invalid'),
  ('00000000-0000-4000-8000-000000000021', 'named@example.invalid'),
  ('00000000-0000-4000-8000-000000000022', 'tagged@example.invalid'),
  ('00000000-0000-4000-8000-000000000023', null),
  ('00000000-0000-4000-8000-000000000024', 'norole@example.invalid');
insert into public.user_roles(user_id, role) values
  ('00000000-0000-4000-8000-000000000001', 'admin'),
  ('00000000-0000-4000-8000-000000000020', 'user'),
  ('00000000-0000-4000-8000-000000000021', 'casting_agent');
insert into public.user_profiles(user_id, full_name, company_name, account_tag) values
  ('00000000-0000-4000-8000-000000000020', '  ', null, ''),
  ('00000000-0000-4000-8000-000000000021', 'Named Person', 'Studio', 'named'),
  ('00000000-0000-4000-8000-000000000022', null, null, 'tagged');
insert into public.fixture_orders(provider_payment_id) values ('pay-1'), ('pay-2');
insert into public.profile_action_logs(id) values ('00000000-0000-4000-8000-0000000000b1');
insert into public.casting_responses(user_id, status, admin_note) values
  ('00000000-0000-4000-8000-000000000020', 'new', 'note about the first'),
  ('00000000-0000-4000-8000-000000000022', 'new', 'note about the second');
commit;

-- 0. What the script leaves installed.
select public.case_expect(
  (select count(*) = 10 and bool_and(
            not has_function_privilege('anon', p.oid, 'execute')
            and not has_function_privilege('authenticated', p.oid, 'execute')
            and has_function_privilege('service_role', p.oid, 'execute'))
   from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
   where ns.nspname = 'public'
     and p.proname in (
       'send_notifications_worker_auth_headers', 'apply_yookassa_profile_payment_succeeded',
       'mark_yookassa_profile_payment_canceled', 'create_app_notification',
       'consume_telegram_support_link_code', 'mark_app_notification_push_attempt',
       'mark_app_notification_email_status', 'feed_actor_name',
       'ensure_admin_task_assignment', 'set_profile_action_delivery_status')),
  '0a ten server-only functions: no guest, no signed-in account, the service role keeps the call');
select public.case_expect(
  (select array_agg(pol.polname::text order by pol.polname::text)
          = array['Users can create own user role', 'Users can update own user role', 'Users can view own role']
   from pg_policy pol where pol.polrelid = 'public.user_roles'::regclass),
  '0b the role table keeps three rules, the old pair is gone');
select public.case_expect(
  (select array_agg(pol.polname::text order by pol.polname::text)
          = array['casting_responses_select_admin', 'casting_responses_select_own']
   from pg_policy pol where pol.polrelid = 'public.casting_responses'::regclass),
  '0c casting responses keep the owner and admin rules only');

-- 1. The worker's headers.
begin;
set local role anon;
select public.case_expect(
  public.case_refused($q$select public.send_notifications_worker_auth_headers()$q$, 'permission denied'),
  '1a a guest cannot read the worker headers');
reset role;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000020', true);
select public.case_expect(
  public.case_refused($q$select public.send_notifications_worker_auth_headers()$q$, 'permission denied'),
  '1b a signed-in account cannot read them');
select set_config('test.uid', '00000000-0000-4000-8000-000000000001', true);
select public.case_expect(
  public.case_refused($q$select public.send_notifications_worker_auth_headers()$q$, 'permission denied'),
  '1c an admin account cannot read them through the API either');
reset role;
set local role service_role;
select public.case_expect(
  (select public.send_notifications_worker_auth_headers() ->> 'Authorization' = 'Bearer local-placeholder'),
  '1d the service role still can');
rollback;

-- 2. Payment results.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000020', true);
select public.case_expect(
  public.case_refused($q$select public.apply_yookassa_profile_payment_succeeded('pay-1')$q$, 'permission denied'),
  '2a a signed-in account cannot mark a payment as paid');
reset role;
set local role anon;
select public.case_expect(
  public.case_refused($q$select public.mark_yookassa_profile_payment_canceled('pay-2')$q$, 'permission denied'),
  '2b a guest cannot cancel a payment');
reset role;
select public.case_expect(
  (select count(*) = 2 from public.fixture_orders where status = 'pending'),
  '2c both orders are untouched');
set local role service_role;
select public.apply_yookassa_profile_payment_succeeded('pay-1');
reset role;
select public.case_expect(
  (select status = 'succeeded' from public.fixture_orders where provider_payment_id = 'pay-1'),
  '2d the payment webhook, with the service role, still marks it');
rollback;

-- 3. Notifications and the rest of the server-only calls.
begin;
set local role anon;
select public.case_expect(
  public.case_refused(
    $q$select public.create_app_notification('00000000-0000-4000-8000-000000000021', 'x', 'y', '/z')$q$,
    'permission denied'),
  '3a a guest cannot send a notification');
select public.case_expect(
  public.case_refused($q$select public.consume_telegram_support_link_code('AAAA', 1, 1, 'x')$q$, 'permission denied'),
  '3b a guest cannot use a Telegram link code');
select public.case_expect(
  public.case_refused(
    $q$select public.ensure_admin_task_assignment('x', 'junk', 'normal', null)$q$, 'permission denied'),
  '3c a guest cannot add a task for the admins');
reset role;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000020', true);
select public.case_expect(
  public.case_refused(
    $q$select public.create_app_notification('00000000-0000-4000-8000-000000000021', 'x', 'y', '/z')$q$,
    'permission denied'),
  '3d a signed-in account cannot send a notification to someone');
select public.case_expect(
  public.case_refused(
    $q$select public.mark_app_notification_push_attempt('00000000-0000-4000-8000-0000000000b1')$q$,
    'permission denied'),
  '3e nor change a delivery mark');
select public.case_expect(
  public.case_refused(
    $q$select public.mark_app_notification_email_status('00000000-0000-4000-8000-0000000000b1', 'sent', null)$q$,
    'permission denied'),
  '3f nor an e-mail mark');
select public.case_expect(
  public.case_refused(
    $q$select public.set_profile_action_delivery_status('00000000-0000-4000-8000-0000000000b1', 'push', 'read', null)$q$,
    'permission denied'),
  '3g nor the status of a profile action');
reset role;
select public.case_expect(
  (select count(*) = 0 from public.app_notifications)
  and (select count(*) = 0 from public.admin_task_assignments)
  and (select status = 'created' from public.profile_action_logs),
  '3h nothing was written by the refused calls');
rollback;

-- 4. The name in a notification, and the database's own trigger.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000020', true);
select public.case_expect(
  public.case_refused(
    $q$select public.feed_actor_name('00000000-0000-4000-8000-000000000021')$q$, 'permission denied'),
  '4a an account cannot ask for someone''s name through the API');
insert into public.likes(user_id, post_owner) values
  ('00000000-0000-4000-8000-000000000020', '00000000-0000-4000-8000-000000000001');
select set_config('test.uid', '00000000-0000-4000-8000-000000000021', true);
insert into public.likes(user_id, post_owner) values
  ('00000000-0000-4000-8000-000000000021', '00000000-0000-4000-8000-000000000001');
select set_config('test.uid', '00000000-0000-4000-8000-000000000022', true);
insert into public.likes(user_id, post_owner) values
  ('00000000-0000-4000-8000-000000000022', '00000000-0000-4000-8000-000000000001');
select set_config('test.uid', '00000000-0000-4000-8000-000000000023', true);
insert into public.likes(user_id, post_owner) values
  ('00000000-0000-4000-8000-000000000023', '00000000-0000-4000-8000-000000000001');
reset role;
select public.case_expect(
  (select count(*) = 4 and count(distinct n.title) = 4
          and bool_and(n.title in (
                '@tagged оценил(а) ваш пост', 'ivan.petrov оценил(а) ваш пост',
                'Named Person оценил(а) ваш пост', 'Кто-то оценил(а) ваш пост'))
   from public.app_notifications n),
  '4b name, then tag, then the part of the address before @, then «Кто-то»');
select public.case_expect(
  (select count(*) = 0 from public.app_notifications n where n.title like '%example.invalid%'),
  '4c no notification carries an address');
select public.case_expect(
  (select count(*) = 4 from public.admin_task_assignments)
  and (select count(*) = 4 from public.fixture_http
       where headers ->> 'Authorization' = 'Bearer local-placeholder'),
  '4d the triggers still add the task and call the worker for each notification');
rollback;

-- 5. Roles.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000020', true);
select public.case_expect(
  public.case_refused(
    $q$update public.user_roles set role = 'casting_agent'
       where user_id = '00000000-0000-4000-8000-000000000020'$q$,
    'row-level security'),
  '5a an account cannot give itself the client role');
select public.case_expect(
  public.case_refused(
    $q$update public.user_roles set role = 'admin'
       where user_id = '00000000-0000-4000-8000-000000000020'$q$,
    'row-level security'),
  '5b nor the admin role');
select set_config('test.uid', '00000000-0000-4000-8000-000000000024', true);
select public.case_expect(
  public.case_refused(
    $q$insert into public.user_roles(user_id, role)
       values ('00000000-0000-4000-8000-000000000024', 'casting_agent')$q$,
    'row-level security'),
  '5c an account without a role row cannot create itself as a client');
insert into public.user_roles(user_id, role)
values ('00000000-0000-4000-8000-000000000024', 'user');
select set_config('test.uid', '00000000-0000-4000-8000-000000000021', true);
update public.user_roles set role = 'user'
where user_id = '00000000-0000-4000-8000-000000000021';
reset role;
select public.case_expect(
  (select string_agg(right(user_id::text, 2) || '=' || role, ' ' order by user_id)
          = '01=admin 20=user 21=user 24=user'
   from public.user_roles),
  '5d the ordinary role can still be written by its owner, and a client can step down');
rollback;

-- 6. Casting responses.
begin;
set local role authenticated;
select set_config('test.uid', '00000000-0000-4000-8000-000000000022', true);
select public.case_expect(
  (select count(*) = 1 and bool_and(admin_note = 'note about the second')
   from public.casting_responses),
  '6a an account reads its own response only');
select set_config('test.uid', '00000000-0000-4000-8000-000000000021', true);
select public.case_expect(
  (select count(*) = 0 from public.casting_responses),
  '6b an account with no responses, a client included, reads none');
select set_config('test.uid', '00000000-0000-4000-8000-000000000001', true);
select public.case_expect(
  (select count(*) = 2 from public.casting_responses),
  '6c an admin reads all');
rollback;

select 'internal functions access cases passed' as result;

-- Disposable local PostgreSQL only. No customer data.
-- Minimal stand-in for what the support scripts expect before
-- sql/support_center_mvp.sql: accounts, staff roles and the notification
-- queue. Run this file first, then from sql/, in this order:
-- support_center_mvp.sql, support_admin_inbox.sql, support_user_replies.sql,
-- support_unread_messages.sql, support_access_and_delete.sql,
-- support_ticket_assignment.sql twice, then support_assignment_cases.sql.
create extension if not exists pgcrypto;
create schema auth;
create role anon;
create role authenticated;
create role service_role;
create table auth.users(id uuid primary key);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('test.uid', true), '')::uuid
$$;

create table public.user_roles(
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null,
  primary key (user_id, role)
);
alter table public.user_roles enable row level security;

-- Stand-in for the queue from push_notifications.sql: it records who would
-- be notified. Clients cannot call it, as on a hardened project.
create table public.fixture_notifications(
  id bigint generated always as identity primary key,
  user_id uuid not null,
  title text,
  body text,
  route text,
  kind text,
  data jsonb
);
alter table public.fixture_notifications enable row level security;
create function public.enqueue_app_notification(
  p_user_id uuid,
  p_title text,
  p_body text,
  p_route text default '',
  p_type text default 'generic',
  p_data jsonb default '{}'::jsonb
) returns uuid
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.fixture_notifications(user_id, title, body, route, kind, data)
  values (p_user_id, p_title, p_body, p_route, p_type, p_data);
  return gen_random_uuid();
end;
$$;
revoke all on function public.enqueue_app_notification(uuid, text, text, text, text, jsonb)
  from public, anon, authenticated;

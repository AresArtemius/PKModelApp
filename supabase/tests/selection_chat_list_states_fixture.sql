-- Disposable local PostgreSQL only. No customer data.
-- Minimal stand-in for what sql/selection_chat_list_states.sql expects: the
-- chat table from selection_chats.sql with row level security on. Only the
-- read rule is reproduced; the cases go through the two functions.
-- Run this file, then sql/selection_chat_list_states.sql twice, then
-- selection_chat_list_states_cases.sql.
create schema auth;
create role anon;
create role authenticated;
create table auth.users(id uuid primary key);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('test.uid', true), '')::uuid
$$;

create table public.selection_chats (
  id uuid primary key,
  model_user_id uuid not null references auth.users(id) on delete cascade,
  agent_user_id uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.selection_chats enable row level security;
create policy "fixture: participants can view chats" on public.selection_chats
  for select to authenticated
  using (auth.uid() in (model_user_id, agent_user_id));
grant select on public.selection_chats to authenticated;

-- Only for an empty disposable database, not the application database.
create schema auth;
create role anon;
create role authenticated;
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('test.uid',true),'')::uuid
$$;
create table public.profiles(id uuid primary key, user_id uuid, full_name text);
create table public.profile_analytics_events(profile_id uuid, event_type text, created_at timestamptz);
create table public.selection_items(profile_id uuid, model_hidden_at timestamptz);
create table public.selection_chats(profile_id uuid);

-- Run only against an empty, disposable PostgreSQL database, never on a Supabase project.
create schema auth;
create role authenticated;
create function auth.uid() returns uuid language sql as $$
  select '00000000-0000-0000-0000-000000000001'::uuid
$$;
create function public.current_user_is_admin() returns boolean language sql as $$
  select current_setting('test.staff', true) = 'yes'
$$;
create function public.current_user_can_create_selections() returns boolean language sql as $$
  select public.current_user_is_admin()
$$;
create table public.castings (id uuid primary key default gen_random_uuid(),project_stage text);
create table public.profiles (id int primary key,user_id uuid default auth.uid(),height int,
  bust int,waist int,hips int,shoe_size int,birth_date date);
create table public.casting_responses (casting_id uuid,profile_id int,user_id uuid default auth.uid(),
  status text not null default 'submitted',primary key(casting_id,profile_id));
-- Closed while the schema is introduced; the cases reopen it without a review.
insert into public.castings(project_stage) values ('shortlist');
insert into public.profiles(id,height,shoe_size) values (1,170,38),(2,175,40),(3,169,38),
  (4,176,40),(5,0,38),(6,null,38),(7,171,39),(8,172,40),(9,168,39),(10,174,40);
update public.profiles set user_id = '00000000-0000-0000-0000-000000000002' where id = 10;

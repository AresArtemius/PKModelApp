-- PK 1.2.0: additive. Existing clients still use get_my_profile_analytics().
-- Requires the same tables and model_hidden_at as that function. Only return
-- aggregates for the caller's own profiles; no event, viewer or contact data.
-- A single JSON object avoids the REST row cap truncating an agency's totals.
create or replace function public.get_my_profile_analytics_breakdown()
returns jsonb
language sql stable
security definer
set search_path = ''
as $$
  with mine as (
    select p.id, coalesce(btrim(p.full_name), '') as name
    from public.profiles p
    where p.user_id = (select auth.uid())
  ),
  events as (
    select e.profile_id,
      count(*) filter (where e.event_type = 'profile_view') as views,
      max(e.created_at) as last_event_at
    from public.profile_analytics_events e
    join mine m on m.id = e.profile_id
    group by e.profile_id
  ),
  selections as (
    select i.profile_id, count(*) as adds
    from public.selection_items i
    join mine m on m.id = i.profile_id
    where i.model_hidden_at is null
    group by i.profile_id
  ),
  chats as (
    select c.profile_id, count(*) as total
    from public.selection_chats c
    join mine m on m.id = c.profile_id
    group by c.profile_id
  )
  select jsonb_build_object(
    'last_event_at', max(e.last_event_at),
    'profiles', coalesce(jsonb_agg(jsonb_build_object(
      'id', m.id, 'name', m.name,
      'views', coalesce(e.views, 0),
      'selection_adds', coalesce(s.adds, 0),
      'chats', coalesce(c.total, 0)
    ) order by lower(m.name), m.id), '[]'::jsonb)
  )
  from mine m
  left join events e on e.profile_id = m.id
  left join selections s on s.profile_id = m.id
  left join chats c on c.profile_id = m.id;
$$;

revoke all on function public.get_my_profile_analytics_breakdown() from public, anon;
grant execute on function public.get_my_profile_analytics_breakdown() to authenticated;

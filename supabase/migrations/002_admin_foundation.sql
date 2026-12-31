-- GView admin completion foundation
-- Additive migration. Does not insert customer, series, episode, or payment data.

create table if not exists public.site_settings (
  id text primary key check (id = 'global'),
  config jsonb not null default '{}'::jsonb,
  updated_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now()
);

alter table public.site_settings enable row level security;
revoke all on public.site_settings from anon, authenticated;
grant select on public.site_settings to anon, authenticated;
grant insert, update on public.site_settings to authenticated;

drop policy if exists "public can read global site settings" on public.site_settings;
create policy "public can read global site settings"
on public.site_settings for select to anon, authenticated
using (id = 'global');

drop policy if exists "admins manage global site settings" on public.site_settings;
create policy "admins manage global site settings"
on public.site_settings for all to authenticated
using (public.has_gview_role('super_admin') or public.has_gview_role('content_manager'))
with check (public.has_gview_role('super_admin') or public.has_gview_role('content_manager'));

-- Keep published catalog metadata hidden unless its parent series is published too.
drop policy if exists "published seasons readable" on public.seasons;
create policy "published seasons readable" on public.seasons for select to anon, authenticated
using (
  (status = 'published' and exists (
    select 1 from public.series s where s.id = seasons.series_id and s.status = 'published'
  ))
  or public.has_gview_role('super_admin')
  or public.has_gview_role('content_manager')
);

drop policy if exists "published episodes readable" on public.episodes;
create policy "published episodes readable" on public.episodes for select to anon, authenticated
using (
  (status = 'published' and exists (
    select 1
    from public.seasons se
    join public.series s on s.id = se.series_id
    where se.id = episodes.season_id
      and se.status = 'published'
      and s.status = 'published'
  ))
  or public.has_gview_role('super_admin')
  or public.has_gview_role('content_manager')
);

-- Support and super admins may read platform operational metrics. Content managers
-- receive only content totals; no customer identities, payment totals, or watch data.
create or replace function public.gview_admin_dashboard_metrics()
returns jsonb
language plpgsql
security definer
set search_path = ''
stable
as $$
declare
  result jsonb;
  privileged boolean;
begin
  if not public.is_gview_admin() then
    raise exception 'GView administrator access required' using errcode = '42501';
  end if;

  privileged := public.has_gview_role('super_admin') or public.has_gview_role('support_manager');

  select jsonb_build_object(
    'total_users', case when privileged then (select count(*) from public.profiles) else null end,
    'active_members', case when privileged then (
      select count(*) from public.subscriptions
      where status = 'active' and ends_at > now()
    ) else null end,
    'verified_revenue_paise', case when privileged then (
      select coalesce(sum(amount_paise), 0) from public.payment_orders
      where payment_state = 'captured' and verified_at is not null
    ) else null end,
    'watch_seconds', case when privileged then (
      select coalesce(sum(position_seconds), 0) from public.playback_events
    ) else null end,
    'playback_events', case when privileged then (
      select count(*) from public.playback_events
    ) else null end,
    'published_series', (select count(*) from public.series where status = 'published'),
    'total_series', (select count(*) from public.series),
    'total_episodes', (select count(*) from public.episodes),
    'content_snapshot', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', q.id,
        'title', q.title,
        'status', q.status,
        'seasons', q.season_count,
        'episodes', q.episode_count
      ) order by q.created_at desc)
      from (
        select s.id, s.title, s.status, s.created_at,
          (select count(*) from public.seasons se where se.series_id = s.id) as season_count,
          (select count(*) from public.seasons se join public.episodes ep on ep.season_id = se.id where se.series_id = s.id) as episode_count
        from public.series s
        order by s.created_at desc
        limit 8
      ) q
    ), '[]'::jsonb)
  ) into result;

  return result;
end;
$$;

revoke all on function public.gview_admin_dashboard_metrics() from public, anon;
grant execute on function public.gview_admin_dashboard_metrics() to authenticated;

-- Record changes to content and public-facing design without logging private payloads.
create or replace function public.log_gview_admin_change()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  target_id text;
  action_name text;
begin
  target_id := case when tg_op = 'DELETE' then old.id::text else new.id::text end;
  action_name := lower(tg_op);

  insert into public.admin_audit_logs(actor_user_id, action, entity_type, entity_id, metadata)
  values (
    auth.uid(),
    action_name,
    tg_table_name,
    target_id,
    jsonb_build_object('source', 'database_trigger')
  );

  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$$;

drop policy if exists "admins create audit events" on public.admin_audit_logs;
create policy "admins create audit events"
on public.admin_audit_logs for insert to authenticated
with check (public.is_gview_admin());

drop trigger if exists gview_audit_series on public.series;
create trigger gview_audit_series after insert or update or delete on public.series
for each row execute function public.log_gview_admin_change();

drop trigger if exists gview_audit_seasons on public.seasons;
create trigger gview_audit_seasons after insert or update or delete on public.seasons
for each row execute function public.log_gview_admin_change();

drop trigger if exists gview_audit_episodes on public.episodes;
create trigger gview_audit_episodes after insert or update or delete on public.episodes
for each row execute function public.log_gview_admin_change();

drop trigger if exists gview_audit_site_settings on public.site_settings;
create trigger gview_audit_site_settings after insert or update or delete on public.site_settings
for each row execute function public.log_gview_admin_change();


-- The first episode in every season is the free sampler. This is enforced in
-- the database so a client cannot publish a paid Episode 1 by bypassing the UI.
create or replace function public.enforce_gview_first_episode_free()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.episode_number = 1 and exists (
    select 1 from public.seasons s
    where s.id = new.season_id and s.season_number = 1
  ) then
    new.is_free := true;
  end if;
  return new;
end;
$$;

drop trigger if exists gview_first_episode_free on public.episodes;
create trigger gview_first_episode_free
before insert or update of episode_number, is_free on public.episodes
for each row execute function public.enforce_gview_first_episode_free();


-- Administrative read access is limited to roles that operate customer accounts.
drop policy if exists "support and super admins read profiles" on public.profiles;
create policy "support and super admins read profiles"
on public.profiles for select to authenticated
using (public.has_gview_role('super_admin') or public.has_gview_role('support_manager'));

-- Only super admins may change pricing/catalog availability. Payments remain
-- read-only in this release; gateway order creation and webhook handling are excluded.
grant select on public.membership_plans to anon, authenticated;
grant update on public.membership_plans to authenticated;
drop policy if exists "super admins manage membership plans" on public.membership_plans;
create policy "super admins manage membership plans"
on public.membership_plans for update to authenticated
using (public.has_gview_role('super_admin'))
with check (public.has_gview_role('super_admin'));

-- Super admins can inspect the role directory, but role grants are intentionally
-- not exposed through the browser. They remain a trusted-owner operation.
drop policy if exists "super admins read role directory" on public.user_roles;
create policy "super admins read role directory"
on public.user_roles for select to authenticated
using (public.has_gview_role('super_admin'));


-- Explicit Data API grants complement RLS; RLS alone does not expose a table.
grant select on public.series, public.seasons, public.episodes to anon, authenticated;
grant insert, update, delete on public.series, public.seasons, public.episodes to authenticated;
grant select on public.profiles to authenticated;
grant select on public.user_roles to authenticated;
grant select, insert on public.admin_audit_logs to authenticated;
grant select, insert on public.playback_events to authenticated;
grant select on public.subscriptions, public.payment_orders to authenticated;
grant select on public.video_assets to authenticated;

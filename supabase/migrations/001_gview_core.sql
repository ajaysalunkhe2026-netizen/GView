-- GView production foundation (Supabase / PostgreSQL)
-- Apply only to a dedicated GView Supabase project after review.
-- Never expose service-role keys or payment/video provider secrets to the browser.

create extension if not exists pgcrypto;

do $$ begin
  create type public.gview_role as enum ('super_admin', 'content_manager', 'support_manager');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.content_status as enum ('draft', 'published', 'coming_soon', 'archived');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.subscription_status as enum ('created', 'active', 'expired', 'cancelled', 'refunded', 'failed');
exception when duplicate_object then null; end $$;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  avatar_url text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.user_roles (
  user_id uuid not null references auth.users(id) on delete cascade,
  role public.gview_role not null,
  granted_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  primary key (user_id, role)
);

create or replace function public.has_gview_role(required_role public.gview_role)
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.user_roles ur
    where ur.user_id = (select auth.uid()) and ur.role = required_role
  );
$$;

create or replace function public.is_gview_admin()
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.user_roles ur
    where ur.user_id = (select auth.uid())
      and ur.role in ('super_admin', 'content_manager', 'support_manager')
  );
$$;

create table if not exists public.series (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  title text not null,
  synopsis text,
  genre text[] not null default '{}',
  poster_url text,
  banner_url text,
  age_rating text,
  release_year integer,
  status public.content_status not null default 'draft',
  featured boolean not null default false,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  published_at timestamptz
);

create table if not exists public.seasons (
  id uuid primary key default gen_random_uuid(),
  series_id uuid not null references public.series(id) on delete cascade,
  season_number integer not null check (season_number > 0),
  title text,
  synopsis text,
  status public.content_status not null default 'draft',
  created_at timestamptz not null default now(),
  unique (series_id, season_number)
);

create table if not exists public.episodes (
  id uuid primary key default gen_random_uuid(),
  season_id uuid not null references public.seasons(id) on delete cascade,
  episode_number integer not null check (episode_number > 0),
  title text not null,
  synopsis text,
  thumbnail_url text,
  duration_seconds integer check (duration_seconds is null or duration_seconds > 0),
  is_free boolean not null default false,
  status public.content_status not null default 'draft',
  release_at timestamptz,
  created_at timestamptz not null default now(),
  unique (season_id, episode_number)
);

-- Provider identifiers are private server-side data, not public catalog fields.
create table if not exists public.video_assets (
  id uuid primary key default gen_random_uuid(),
  episode_id uuid not null unique references public.episodes(id) on delete cascade,
  provider text not null default 'cloudflare_stream',
  provider_video_id text not null unique,
  processing_state text not null default 'pending',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.membership_plans (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null,
  amount_paise integer not null check (amount_paise > 0),
  currency text not null default 'INR' check (currency = 'INR'),
  duration_days integer not null check (duration_days > 0),
  active boolean not null default true,
  display_order integer not null default 0,
  created_at timestamptz not null default now()
);

insert into public.membership_plans (code, name, amount_paise, duration_days, display_order)
values ('monthly', '1 Month', 9900, 30, 1),
       ('half_year', '6 Months', 29900, 180, 2),
       ('annual', '1 Year', 59900, 365, 3)
on conflict (code) do nothing;

create table if not exists public.subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  plan_id uuid not null references public.membership_plans(id) on delete restrict,
  status public.subscription_status not null default 'created',
  starts_at timestamptz,
  ends_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (ends_at is null or starts_at is null or ends_at > starts_at)
);

create table if not exists public.payment_orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  subscription_id uuid references public.subscriptions(id) on delete set null,
  provider text not null default 'razorpay',
  provider_order_id text unique,
  provider_payment_id text unique,
  amount_paise integer not null check (amount_paise > 0),
  currency text not null default 'INR' check (currency = 'INR'),
  payment_state text not null default 'created',
  verified_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.playback_events (
  id bigint generated always as identity primary key,
  user_id uuid references auth.users(id) on delete set null,
  episode_id uuid not null references public.episodes(id) on delete cascade,
  event_name text not null check (event_name in ('play', 'progress', 'complete', 'error', 'buffer')),
  position_seconds integer check (position_seconds is null or position_seconds >= 0),
  created_at timestamptz not null default now()
);

create table if not exists public.admin_audit_logs (
  id bigint generated always as identity primary key,
  actor_user_id uuid references auth.users(id) on delete set null,
  action text not null,
  entity_type text not null,
  entity_id text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists seasons_series_idx on public.seasons(series_id);
create index if not exists episodes_season_idx on public.episodes(season_id);
create index if not exists subscriptions_user_status_idx on public.subscriptions(user_id, status);
create index if not exists payment_orders_user_idx on public.payment_orders(user_id);
create index if not exists playback_events_episode_created_idx on public.playback_events(episode_id, created_at desc);
create index if not exists audit_logs_created_idx on public.admin_audit_logs(created_at desc);

alter table public.profiles enable row level security;
alter table public.user_roles enable row level security;
alter table public.series enable row level security;
alter table public.seasons enable row level security;
alter table public.episodes enable row level security;
alter table public.video_assets enable row level security;
alter table public.membership_plans enable row level security;
alter table public.subscriptions enable row level security;
alter table public.payment_orders enable row level security;
alter table public.playback_events enable row level security;
alter table public.admin_audit_logs enable row level security;

-- Profile: users can read/update only their own basic profile.
drop policy if exists "profile read own" on public.profiles;
create policy "profile read own" on public.profiles for select to authenticated using (id = (select auth.uid()));
drop policy if exists "profile update own" on public.profiles;
create policy "profile update own" on public.profiles for update to authenticated using (id = (select auth.uid())) with check (id = (select auth.uid()));

-- Role records are readable only by the account owner; grants are service/admin controlled.
drop policy if exists "read own roles" on public.user_roles;
create policy "read own roles" on public.user_roles for select to authenticated using (user_id = (select auth.uid()));

-- Published catalog is public; content managers and super admins can manage catalog.
drop policy if exists "published series readable" on public.series;
create policy "published series readable" on public.series for select to anon, authenticated
using (status = 'published' or public.has_gview_role('super_admin') or public.has_gview_role('content_manager'));
drop policy if exists "content managers manage series" on public.series;
create policy "content managers manage series" on public.series for all to authenticated
using (public.has_gview_role('super_admin') or public.has_gview_role('content_manager'))
with check (public.has_gview_role('super_admin') or public.has_gview_role('content_manager'));

drop policy if exists "published seasons readable" on public.seasons;
create policy "published seasons readable" on public.seasons for select to anon, authenticated
using (status = 'published' or public.has_gview_role('super_admin') or public.has_gview_role('content_manager'));
drop policy if exists "content managers manage seasons" on public.seasons;
create policy "content managers manage seasons" on public.seasons for all to authenticated
using (public.has_gview_role('super_admin') or public.has_gview_role('content_manager'))
with check (public.has_gview_role('super_admin') or public.has_gview_role('content_manager'));

drop policy if exists "published episodes readable" on public.episodes;
create policy "published episodes readable" on public.episodes for select to anon, authenticated
using (status = 'published' or public.has_gview_role('super_admin') or public.has_gview_role('content_manager'));
drop policy if exists "content managers manage episodes" on public.episodes;
create policy "content managers manage episodes" on public.episodes for all to authenticated
using (public.has_gview_role('super_admin') or public.has_gview_role('content_manager'))
with check (public.has_gview_role('super_admin') or public.has_gview_role('content_manager'));

-- Never expose Stream identifiers or payment provider references directly to client roles.
drop policy if exists "video assets admin only" on public.video_assets;
create policy "video assets admin only" on public.video_assets for all to authenticated
using (public.has_gview_role('super_admin') or public.has_gview_role('content_manager'))
with check (public.has_gview_role('super_admin') or public.has_gview_role('content_manager'));

drop policy if exists "active plans readable" on public.membership_plans;
create policy "active plans readable" on public.membership_plans for select to anon, authenticated
using (active = true or public.has_gview_role('super_admin'));

drop policy if exists "read own subscriptions" on public.subscriptions;
create policy "read own subscriptions" on public.subscriptions for select to authenticated
using (user_id = (select auth.uid()) or public.has_gview_role('super_admin') or public.has_gview_role('support_manager'));

drop policy if exists "read own payment orders" on public.payment_orders;
create policy "read own payment orders" on public.payment_orders for select to authenticated
using (user_id = (select auth.uid()) or public.has_gview_role('super_admin') or public.has_gview_role('support_manager'));

drop policy if exists "insert own playback events" on public.playback_events;
create policy "insert own playback events" on public.playback_events for insert to authenticated
with check (user_id = (select auth.uid()));
drop policy if exists "read own playback events" on public.playback_events;
create policy "read own playback events" on public.playback_events for select to authenticated
using (user_id = (select auth.uid()) or public.has_gview_role('super_admin'));

drop policy if exists "audit logs admin read" on public.admin_audit_logs;
create policy "audit logs admin read" on public.admin_audit_logs for select to authenticated
using (public.has_gview_role('super_admin'));

-- Profile bootstrap for new auth users.
create or replace function public.handle_new_gview_user()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  insert into public.profiles (id, display_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'name', new.raw_user_meta_data ->> 'full_name'))
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created_gview on auth.users;
create trigger on_auth_user_created_gview
after insert on auth.users
for each row execute procedure public.handle_new_gview_user();

-- Admin role grants must be performed manually by a trusted project owner after
-- verifying the recipient. Do not create a public/self-service role assignment endpoint.

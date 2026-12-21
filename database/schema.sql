-- GView production data model foundation
-- PostgreSQL. Review and apply only after selecting the hosting/auth provider.
-- This migration creates structure only; it does not configure authentication or RLS.

create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key,
  display_name text,
  phone text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.roles (
  id smallint generated always as identity primary key,
  code text not null unique check (code in ('super_admin','content_manager','support_manager','member')),
  description text not null
);

create table if not exists public.permissions (
  id smallint generated always as identity primary key,
  code text not null unique,
  description text not null
);

create table if not exists public.role_permissions (
  role_id smallint not null references public.roles(id) on delete cascade,
  permission_id smallint not null references public.permissions(id) on delete cascade,
  primary key (role_id, permission_id)
);

create table if not exists public.user_roles (
  user_id uuid not null references public.profiles(id) on delete cascade,
  role_id smallint not null references public.roles(id) on delete restrict,
  assigned_by uuid references public.profiles(id) on delete set null,
  assigned_at timestamptz not null default now(),
  primary key (user_id, role_id)
);

create table if not exists public.series (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  title text not null,
  synopsis text not null default '',
  genre text[] not null default '{}',
  poster_url text,
  banner_url text,
  status text not null default 'draft' check (status in ('draft','published','coming_soon','archived')),
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  published_at timestamptz
);

create table if not exists public.seasons (
  id uuid primary key default gen_random_uuid(),
  series_id uuid not null references public.series(id) on delete cascade,
  season_number integer not null check (season_number > 0),
  title text,
  created_at timestamptz not null default now(),
  unique (series_id, season_number)
);

create table if not exists public.episodes (
  id uuid primary key default gen_random_uuid(),
  season_id uuid not null references public.seasons(id) on delete cascade,
  episode_number integer not null check (episode_number > 0),
  title text not null,
  synopsis text not null default '',
  duration_seconds integer check (duration_seconds is null or duration_seconds > 0),
  stream_uid text unique,
  is_free boolean not null default false,
  status text not null default 'draft' check (status in ('draft','published','scheduled','archived')),
  release_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (season_id, episode_number)
);

create table if not exists public.plans (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null,
  amount_paise integer not null check (amount_paise >= 0),
  currency char(3) not null default 'INR',
  duration_days integer not null check (duration_days > 0),
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete restrict,
  plan_id uuid not null references public.plans(id) on delete restrict,
  status text not null check (status in ('created','active','expired','cancelled','payment_failed','refunded')),
  starts_at timestamptz,
  ends_at timestamptz,
  created_at timestamptz not null default now(),
  check (ends_at is null or starts_at is null or ends_at > starts_at)
);

create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete restrict,
  subscription_id uuid references public.subscriptions(id) on delete set null,
  provider text not null default 'razorpay',
  provider_order_id text unique,
  provider_payment_id text unique,
  amount_paise integer not null check (amount_paise > 0),
  currency char(3) not null default 'INR',
  status text not null check (status in ('created','authorized','captured','failed','refunded')),
  verified_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.playback_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.profiles(id) on delete set null,
  episode_id uuid not null references public.episodes(id) on delete cascade,
  event_type text not null check (event_type in ('play','progress','complete','error')),
  position_seconds integer check (position_seconds is null or position_seconds >= 0),
  occurred_at timestamptz not null default now()
);

create table if not exists public.audit_logs (
  id bigint generated always as identity primary key,
  actor_user_id uuid references public.profiles(id) on delete set null,
  action text not null,
  resource_type text not null,
  resource_id text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists seasons_series_idx on public.seasons(series_id);
create index if not exists episodes_season_idx on public.episodes(season_id);
create index if not exists subscriptions_user_status_idx on public.subscriptions(user_id, status);
create index if not exists payments_user_created_idx on public.payments(user_id, created_at desc);
create index if not exists playback_episode_time_idx on public.playback_events(episode_id, occurred_at desc);
create index if not exists audit_actor_time_idx on public.audit_logs(actor_user_id, created_at desc);

insert into public.roles (code, description) values
  ('super_admin', 'Full platform administration'),
  ('content_manager', 'Manage series, seasons, episodes and artwork'),
  ('support_manager', 'Limited user support and account assistance'),
  ('member', 'Standard viewer account')
on conflict (code) do nothing;

insert into public.plans (code, name, amount_paise, duration_days) values
  ('monthly', 'Monthly', 9900, 30),
  ('six_months', '6 Months', 29900, 180),
  ('annual', 'Annual', 59900, 365)
on conflict (code) do nothing;

-- IMPORTANT:
-- 1) Configure provider-backed authentication before allowing sign-ins.
-- 2) Add and test row-level security policies before exposing any table to clients.
-- 3) Only trusted server code may assign privileged roles or mark payments verified.
-- 4) Never store provider API secrets in browser code.

PRAGMA foreign_keys = ON;
CREATE TABLE IF NOT EXISTS users (
 id TEXT PRIMARY KEY,
 email TEXT NOT NULL UNIQUE COLLATE NOCASE,
 password_hash TEXT NOT NULL,
 display_name TEXT,
 email_verified INTEGER NOT NULL DEFAULT 0,
 created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
 updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS admin_users (
 id TEXT PRIMARY KEY,
 username TEXT NOT NULL UNIQUE COLLATE NOCASE,
 display_name TEXT NOT NULL,
 role TEXT NOT NULL CHECK(role IN ('super_admin','content_manager','support_manager')),
 active INTEGER NOT NULL DEFAULT 1,
 created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS sessions (
 id TEXT PRIMARY KEY,
 user_id TEXT REFERENCES users(id) ON DELETE CASCADE,
 admin_id TEXT REFERENCES admin_users(id) ON DELETE CASCADE,
 token_hash TEXT NOT NULL UNIQUE,
 expires_at TEXT NOT NULL,
 created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
 CHECK ((user_id IS NOT NULL AND admin_id IS NULL) OR (user_id IS NULL AND admin_id IS NOT NULL))
);
CREATE INDEX IF NOT EXISTS sessions_expiry_idx ON sessions(expires_at);
CREATE TABLE IF NOT EXISTS series (
 id TEXT PRIMARY KEY,
 slug TEXT NOT NULL UNIQUE,
 title TEXT NOT NULL,
 synopsis TEXT,
 genre TEXT NOT NULL DEFAULT '[]',
 poster_url TEXT,
 banner_url TEXT,
 age_rating TEXT,
 release_year INTEGER,
 status TEXT NOT NULL DEFAULT 'draft' CHECK(status IN ('draft','published','coming_soon','archived')),
 featured INTEGER NOT NULL DEFAULT 0,
 created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
 updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
 published_at TEXT
);
CREATE TABLE IF NOT EXISTS seasons (
 id TEXT PRIMARY KEY,
 series_id TEXT NOT NULL REFERENCES series(id) ON DELETE CASCADE,
 season_number INTEGER NOT NULL CHECK(season_number > 0),
 title TEXT,
 synopsis TEXT,
 status TEXT NOT NULL DEFAULT 'draft' CHECK(status IN ('draft','published','coming_soon','archived')),
 created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
 UNIQUE(series_id,season_number)
);
CREATE TABLE IF NOT EXISTS episodes (
 id TEXT PRIMARY KEY,
 season_id TEXT NOT NULL REFERENCES seasons(id) ON DELETE CASCADE,
 episode_number INTEGER NOT NULL CHECK(episode_number > 0),
 title TEXT NOT NULL,
 synopsis TEXT,
 thumbnail_url TEXT,
 duration_seconds INTEGER,
 is_free INTEGER NOT NULL DEFAULT 0,
 status TEXT NOT NULL DEFAULT 'draft' CHECK(status IN ('draft','published','coming_soon','archived')),
 release_at TEXT,
 created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
 UNIQUE(season_id,episode_number)
);
CREATE TABLE IF NOT EXISTS video_assets (
 id TEXT PRIMARY KEY,
 episode_id TEXT NOT NULL UNIQUE REFERENCES episodes(id) ON DELETE CASCADE,
 provider TEXT NOT NULL DEFAULT 'cloudflare_stream',
 provider_video_id TEXT NOT NULL UNIQUE,
 processing_state TEXT NOT NULL DEFAULT 'pending',
 created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS membership_plans (
 id TEXT PRIMARY KEY,
 code TEXT NOT NULL UNIQUE,
 name TEXT NOT NULL,
 amount_paise INTEGER NOT NULL CHECK(amount_paise > 0),
 currency TEXT NOT NULL DEFAULT 'INR',
 duration_days INTEGER NOT NULL CHECK(duration_days > 0),
 active INTEGER NOT NULL DEFAULT 1,
 display_order INTEGER NOT NULL DEFAULT 0,
 created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
INSERT OR IGNORE INTO membership_plans(id,code,name,amount_paise,duration_days,display_order) VALUES
('plan_monthly','monthly','1 Month',9900,30,1),
('plan_half_year','half_year','6 Months',29900,180,2),
('plan_annual','annual','1 Year',59900,365,3);
CREATE TABLE IF NOT EXISTS subscriptions (
 id TEXT PRIMARY KEY,
 user_id TEXT NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
 plan_id TEXT NOT NULL REFERENCES membership_plans(id) ON DELETE RESTRICT,
 status TEXT NOT NULL DEFAULT 'created' CHECK(status IN ('created','active','expired','cancelled','refunded','failed')),
 starts_at TEXT,
 ends_at TEXT,
 created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
 updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS subscriptions_user_status_idx ON subscriptions(user_id,status);
CREATE TABLE IF NOT EXISTS payment_orders (
 id TEXT PRIMARY KEY,
 user_id TEXT NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
 subscription_id TEXT REFERENCES subscriptions(id) ON DELETE SET NULL,
 provider TEXT NOT NULL DEFAULT 'razorpay',
 provider_order_id TEXT UNIQUE,
 provider_payment_id TEXT UNIQUE,
 amount_paise INTEGER NOT NULL CHECK(amount_paise > 0),
 currency TEXT NOT NULL DEFAULT 'INR',
 payment_state TEXT NOT NULL DEFAULT 'created',
 verified_at TEXT,
 created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS playback_events (
 id INTEGER PRIMARY KEY AUTOINCREMENT,
 user_id TEXT REFERENCES users(id) ON DELETE SET NULL,
 episode_id TEXT NOT NULL REFERENCES episodes(id) ON DELETE CASCADE,
 event_name TEXT NOT NULL CHECK(event_name IN ('play','progress','complete','error','buffer')),
 position_seconds INTEGER,
 created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS admin_audit_logs (
 id INTEGER PRIMARY KEY AUTOINCREMENT,
 actor_admin_id TEXT REFERENCES admin_users(id) ON DELETE SET NULL,
 action TEXT NOT NULL,
 entity_type TEXT NOT NULL,
 entity_id TEXT,
 metadata TEXT NOT NULL DEFAULT '{}',
 created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS site_settings (
 key TEXT PRIMARY KEY,
 value TEXT NOT NULL,
 updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS audit_created_idx ON admin_audit_logs(created_at DESC);
CREATE INDEX IF NOT EXISTS playback_episode_created_idx ON playback_events(episode_id,created_at DESC);
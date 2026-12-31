-- GView admin credential storage. Password hashes are provisioned out-of-band and never committed.
CREATE TABLE IF NOT EXISTS admin_credentials (
 admin_id TEXT PRIMARY KEY REFERENCES admin_users(id) ON DELETE CASCADE,
 salt TEXT NOT NULL,
 password_hash TEXT NOT NULL,
 updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

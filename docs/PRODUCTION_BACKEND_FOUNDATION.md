# GView production backend foundation

## What is in this branch
- `database/schema.sql`: initial PostgreSQL data model for profiles, roles/permissions, series, seasons, episodes, plans, subscriptions, payments, playback events and audit logs.
- Includes the agreed plan prices as integer paise: ₹99, ₹299 and ₹599.
- Includes the default free-episode flag on episodes; server-side entitlement rules still need implementation.

## Current repository reality
The current production branch is a static HTML/CSS/JS prototype (no package manifest, backend, database client or authentication provider). A secure admin login cannot be implemented safely in browser-only code.

## Decisions required before wiring the backend
Recommended simplest path: Supabase Auth + managed PostgreSQL, with the existing Vercel deployment hosting a Next.js application/API. Cloudflare Stream and Razorpay remain the planned media/payment providers.

Before implementation, confirm:
1. Supabase for authentication and PostgreSQL (or name another provider).
2. Whether admin sign-in should use email/password plus mandatory MFA.
3. Which email address should receive the initial Super Admin invitation.

## Security requirements before launch
- Enable row-level security on every user-facing table and test policies.
- Enforce role permissions in server-side API handlers; never trust a role sent by the browser.
- Keep Supabase service-role, Cloudflare and Razorpay secrets in server environment variables only.
- Verify Razorpay signatures and webhooks server-side before activating subscriptions.
- Issue short-lived Cloudflare playback tokens only after checking episode entitlement.
- Add rate limiting, audit logging, backups and restore testing.

## Not yet implemented
No live database has been provisioned, no migration has been applied, no authentication is active, no admin accounts exist, and no payment/video integration is connected. This branch is a reviewed schema foundation only.

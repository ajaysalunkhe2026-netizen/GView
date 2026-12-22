# GView — Your Story Universe

GView is a web-series-first OTT product.

## Product decisions
- Web series only; no Movies, Live TV, Kids, Music or Documentary sections.
- Episode 1 of each published series is free by default.
- Proposed plans: ₹99 / 1 month, ₹299 / 6 months, ₹599 / 1 year.
- Planned providers: Vercel (hosting), Cloudflare Stream (video), Razorpay (payments).
- One shared backend and database should serve website, Android, PWA and future TV apps.

## Current branch
- `index.html`: refreshed responsive storefront prototype.
- `admin.html`: visual Command Center prototype.
- `assets/gview-logo.svg`: existing brand asset.\n- `supabase/migrations/001_gview_core.sql`: reviewed starter schema for profiles, admin roles, series, seasons, episodes, plans, subscriptions, payment records, playback events and audit logs, with initial RLS policies.

## Important status
The storefront and admin page are frontend prototypes only. They do not provide real accounts, persistent content management, payment processing, video playback, role enforcement or analytics. The admin page is a live UI preview, not a secure operational admin panel; do not enter real customer/payment data. The SQL migration is a repository artifact only and has NOT been applied to a Supabase project. Never place provider secrets in browser code.

## Recommended production architecture
- Frontend: Next.js on Vercel.
- Backend: server-side API routes / serverless functions.
- Database: managed PostgreSQL with migrations and backups.
- Authentication: managed auth, secure sessions, MFA for administrators and server-enforced RBAC.
- Video: Cloudflare Stream; create authenticated direct-upload URLs server-side and issue short-lived playback tokens after entitlement checks.
- Payments: Razorpay orders created server-side; verify signatures and signed webhooks before activating subscriptions; maintain an auditable payment ledger.
- Analytics: events for registration, subscription, playback start/progress/completion, errors and buffering.
- Admin roles: Super Admin, Content Manager and Support Manager; enforce least privilege on every API endpoint.
- Security: audit logs, rate limiting, CSRF protection where applicable, validation, secret management and backup/restore tests.

## Production milestones
1. Confirm database/auth provider and configure Vercel environment variables.
2. Implement schema for users, roles, series, seasons, episodes, plans, subscriptions, payments, playback entitlements and audit events.
3. Implement authentication, MFA and RBAC.
4. Implement content CRUD and secure Cloudflare Stream upload/playback.
5. Implement Razorpay order, webhook verification, refunds and subscription lifecycle.
6. Connect analytics and test storefront, admin workflows and Android/PWA clients.

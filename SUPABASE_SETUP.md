# FACT18 Supabase Setup

This repository contains a version-controlled Supabase foundation. No remote database reset is required or authorised by these instructions.

## What is included

- 54 application tables across identity/RBAC, catalogue, shopping, orders, marketing, CMS, fulfilment, rate limiting and administration.
- Variant-level prices and inventory; all monetary values are integer paise.
- Flexible category attributes for sarees, blouses, jewellery and future accessories.
- RLS on every exposed application table with anonymous, customer, staff and administrator boundaries.
- Seven Storage buckets with MIME/size restrictions and public/private access policies.
- Atomic, idempotent `create_order` PostgreSQL function and authenticated Edge Function wrapper.
- Idempotent development seed derived from the 55 existing `F18-*` demonstration products.
- pgTAP RLS tests for anonymous, customer, catalogue staff and administrator roles.

## Prerequisites

Install Docker Desktop and the Supabase CLI. The CLI can be run without a global installation:

```bash
npx supabase --version
```

The frontend requires these browser-safe values in `.env.local`:

```dotenv
VITE_SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co
VITE_SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY
VITE_SITE_URL=https://YOUR_PRODUCTION_DOMAIN
```

Never use a service-role key in a `VITE_*` variable. Service-role credentials belong only in Supabase-managed Edge Function secrets or another trusted server environment.

## Local database: apply, seed and test

The safest full verification path is local:

```bash
npx supabase start
npx supabase db reset
npx supabase test db
npx supabase status
```

`db reset` is destructive only to the local Supabase container. It applies every file in `supabase/migrations/`, then runs `supabase/seed.sql`.

Regenerate checked-in TypeScript types after a local reset:

```bash
npx supabase gen types typescript --local > src/types/database.types.ts
```

## Existing remote project: non-destructive migration

Review pending changes before pushing:

```bash
npx supabase login
npx supabase link --project-ref YOUR_PROJECT_REF
npx supabase migration list
npx supabase db push --dry-run
npx supabase db push
```

Do **not** run `supabase db reset --linked`. `db push` applies only unapplied migration files and does not load development seed data.

After a verified remote migration, regenerate authoritative types:

```bash
npx supabase gen types typescript --linked > src/types/database.types.ts
```

If the remote project should contain the demonstration catalogue, review `supabase/seed.sql` first, then run it once through the Supabase SQL Editor. It is idempotent and marks imported products with `metadata.demonstration = true`. Do not use production customer, payment, review or sales data in this seed.

## Storage assets

Migrations create these buckets:

| Bucket | Access | Limit | MIME types |
|---|---|---:|---|
| `product-images` | Public read, catalogue/content staff write | 10 MB | JPEG, PNG, WebP, AVIF |
| `category-images` | Public read, catalogue/content staff write | 10 MB | JPEG, PNG, WebP, AVIF |
| `collection-images` | Public read, catalogue/content staff write | 10 MB | JPEG, PNG, WebP, AVIF |
| `website-banners` | Public read, catalogue/content staff write | 15 MB | JPEG, PNG, WebP, AVIF |
| `customer-avatars` | Private, owner folder | 5 MB | JPEG, PNG, WebP |
| `invoices` | Private, owner/staff read | 10 MB | PDF |
| `return-attachments` | Private, owner/staff | 15 MB | JPEG, PNG, WebP, PDF |

The seed references `product-images/demo/product-1.jpg` through `product-8.jpg`. Upload the authorised files from `public/images/product-*.jpg` to those paths before switching the storefront from local imagery.

Private object paths must begin with the owner's UUID:

```text
customer-avatars/<user-id>/avatar.webp
invoices/<user-id>/<invoice-number>.pdf
return-attachments/<user-id>/<return-id>/<filename>
```

Use short-lived signed URLs for private downloads.

## Edge Function

Deploy the authenticated order wrapper after migrations:

```bash
npx supabase functions serve create-order
npx supabase functions deploy create-order --project-ref YOUR_PROJECT_REF
```

Supabase injects `SUPABASE_URL` and `SUPABASE_ANON_KEY`. The function forwards the caller's JWT to the database RPC; it never accepts prices, totals or stock values from the browser.

## Connection validation

The app exposes `validateSupabaseConnection()` in `src/lib/supabase.ts`. It performs a harmless read against public website settings and returns a safe result rather than throwing configuration details into the UI.

For a remote smoke test after `db push`, use the SQL Editor:

```sql
select count(*) as application_tables
from information_schema.tables
where table_schema = 'public' and table_type = 'BASE TABLE';

select tablename, rowsecurity
from pg_tables
where schemaname = 'public'
order by tablename;

select id, public, file_size_limit, allowed_mime_types
from storage.buckets
order by id;
```

## Administrator assignment

Never let clients write `user_roles`. Assign roles only from a trusted SQL session or server-side administrative workflow:

```sql
insert into public.user_roles(user_id, role_id, assigned_by)
select 'USER_UUID', id, 'ADMIN_USER_UUID'
from public.roles
where code = 'admin'
on conflict do nothing;
```

The only supported application roles are `customer` and `admin`. Do not assign roles from browser code.

## Phase 2 authentication configuration

In Supabase Dashboard → Authentication → URL Configuration, set the production Site URL and allow these exact redirect destinations for each deployed environment:

```text
https://YOUR_DOMAIN/auth/callback
https://YOUR_DOMAIN/reset-password
http://localhost:5173/auth/callback
http://localhost:5173/reset-password
```

Enable email confirmation before production, configure an authenticated SMTP provider, and customise the verification and password-recovery templates. Google OAuth and phone OTP remain disabled until their provider credentials and operational policies are supplied.

### Secure first-admin bootstrap

1. Register the intended administrator through the normal customer registration flow and verify their email.
2. In a trusted Supabase SQL Editor session, locate that exact verified user. Never run this from the browser and never expose a service-role key.
3. Replace the placeholder below at execution time and assign the first role:

```sql
do $$
declare
  target_user uuid;
  target_role uuid;
begin
  select id into strict target_user
  from auth.users
  where lower(email) = lower('REPLACE_WITH_VERIFIED_ADMIN_EMAIL')
    and email_confirmed_at is not null;

  select id into strict target_role
  from public.roles
  where code = 'admin';

  insert into public.user_roles (user_id, role_id, assigned_by)
  values (target_user, target_role, target_user)
  on conflict do nothing;
end $$;
```

After bootstrap, use a trusted administrative workflow for every further assignment and retain an audit trail. Public users cannot write `user_roles` under the installed RLS policies.

Before production launch, enable a TOTP factor for every privileged account and verify that admin sessions reach Authenticator Assurance Level 2 (`aal2`). Production admin routes reject privileged sessions that have not reached AAL2. Recovery codes and account-recovery ownership must be documented operationally.

## Phase 3 admin dashboard

Phase 3 adds the `/admin` operations workspace and two production migrations:

- `202612060012_admin_enums.sql` expands the fulfilment workflow and inventory movement types.
- `202612060013_admin_operations.sql` adds permission discovery, secured dashboard aggregates, controlled stock adjustments, validated order transitions, support/inventory read policies, and immutable audit triggers.

Migration `202612060020_admin_customer_roles.sql` replaces the legacy multi-role model with `admin` and `customer`. The Staff/Permissions UI and `admin-staff` Edge Function are intentionally removed; new admins are provisioned only through trusted manual or service-role operations.

Revenue metrics recognise only authorised or paid, non-cancelled orders. Inventory changes must go through `adjust_inventory`, which requires a reason, prevents stock falling below reserved quantity, records an inventory transaction and writes an audit event. Order status changes must go through `update_order_status`; the function enforces the configured transition graph and cannot verify online payments.

After deployment, test `admin` and `customer` with dedicated non-production accounts. Verify route protection, RLS denial, image uploads, stock adjustments, order transitions and CSV exports before granting production access.

## Phase 4 commerce and fulfilment

Phase 4 adds four migrations and two deployed Edge Functions:

- `202612060014_commerce_foundation.sql` adds trusted cart quotes, configurable shipping/tax, idempotent COD order creation, inventory reservations, cancellation and owner-only tracking.
- `202612060015_fulfilment_returns.sql` adds stock commit/release handling, manual shipment management, return/exchange eligibility and customer notifications.
- `202612060016_checkout_idempotency.sql` serializes duplicate checkout retries and restores coupon usage when an order is cancelled.
- `202612060017_cart_variable_fix.sql` removes PL/pgSQL name ambiguity discovered by the production schema linter.
- `create-order` is the authenticated checkout boundary and calls the seven-argument `create_order` PostgreSQL function.
- `generate-invoice` creates a private PDF from immutable order records and returns a five-minute signed download URL.

Before accepting orders, configure these `website_settings` from the admin settings workspace: `business_name`, `business_address`, `gst_number`, `invoice_prefix`, `tax_rate_basis_points`, `return_window_days`, and finally `cod_eligible=true`. Invoice generation refuses to invent missing legal or GST details.

Razorpay and Shiprocket are interfaces only and deliberately throw a not-configured error. Do not expose either option until server-side verification, webhooks and operational reconciliation have been implemented. The `expire_abandoned_orders()` function is ready for future online-payment reservations; schedule it only when online payments are enabled.

## Migration status for this repository

Applied and verified on 6 December 2026 against production project `xfrrpvwaenbagwdguxbn`:

- All eighteen migration versions are recorded as applied, including `202612060018_phase5_security_hardening.sql`.
- Migration 018 introduced RBAC auditing and authenticated operation rate limits; migration 020 supersedes its legacy multi-role policies with trusted Admin/Customer assignments.
- All exposed application tables, including the sensitive-operation ledger, have RLS enabled.
- The seven required Storage buckets exist with the configured limits and access modes.
- The development seed contains 55 demonstration products, 79 variants, 79 inventory rows, 15 collections and 168 matching-product links.
- Supabase database lint reports no schema errors.
- The `create-order` and `generate-invoice` Edge Functions are deployed; the obsolete `admin-staff` function is removed.
- An anonymous REST/RLS smoke test returns exactly 55 published products.

The database schema already existed before migration history was recorded, so the matching early versions were reconciled with `supabase migration repair --status applied`; no tables were dropped or reset. Migration 018 was applied normally with `supabase db push` on 6 December 2026.

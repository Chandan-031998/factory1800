# FACT18 Supabase Setup

This repository contains a version-controlled Supabase foundation. No remote database reset is required or authorised by these instructions.

## What is included

- Application tables across identity/RBAC, catalogue, shopping, orders, marketing, CMS, fulfilment, rate limiting and administration.
- Variant-level prices and inventory; all monetary values are integer paise.
- Flexible category attributes for sarees, blouses, jewellery and future accessories.
- RLS on every exposed application table with anonymous, customer, staff and administrator boundaries.
- Storage buckets with MIME and size restrictions and public or private access policies.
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

Use an isolated local stack. Review the historical Seller bootstrap prerequisite before starting a fresh replay.

```bash
npx supabase start
npx supabase db reset
npx supabase test db
npx supabase status
```

`db reset` is destructive only to the local Supabase container. It applies the migration chain and runs `supabase/seed.sql`. The early Vendor migrations assume a pre-existing Seller baseline. See the [Seller baseline setup](FACTORY1800_STAGING_SETUP.md) and the [Phase 5B staging plan](FACTORY1800_PHASE5B_STAGING_ACCEPTANCE_PLAN.md) before assuming a fresh reset can supply those objects. For the SQL acceptance files under `supabase/tests/`, follow each file’s disposable database and Unix-socket guard.

Regenerate checked-in TypeScript types after a local reset:

```bash
npx supabase gen types typescript --local > src/types/database.types.ts
```

## Existing remote project: non-destructive migration

After explicit approval and independent confirmation of the target project, inspect migration history and dry-run pending changes.

```bash
npx supabase login
npx supabase link --project-ref YOUR_PROJECT_REF
npx supabase migration list --remote
npx supabase db push --dry-run --remote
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

Public account registration assigns the customer role. Staff capabilities come from the database role and permission mapping, including scoped catalogue, support, warehouse, finance and reporting roles. Use the authorized Staff Access workflow to manage staff.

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

Before production launch, enable a TOTP factor for every privileged account and verify that admin sessions reach Authenticator Assurance Level 2 (`aal2`). Every protected Admin route requires AAL2 in production. Sensitive core, Vendor and Custom Studio routes also require it in development. Recovery codes and account-recovery ownership must be documented operationally.

## Phase 3 admin dashboard

Phase 3 adds the `/admin` operations workspace and two production migrations:

- `202612060012_admin_enums.sql` expands the fulfilment workflow and inventory movement types.
- `202612060013_admin_operations.sql` adds permission discovery, secured dashboard aggregates, controlled stock adjustments, validated order transitions, support/inventory read policies, and immutable audit triggers.

Migration 020 simplified the historical role model. Migrations 071 and 081 define the later core staff access controls and workspaces. The repository includes the Staff Access screen and the `admin-staff` Edge Function. Use a privileged AAL2 session for staff administration. Sensitive operations also check permissions and assurance in the database or Edge handler.

Revenue metrics recognise only authorised or paid, non-cancelled orders. Inventory changes must go through `adjust_inventory`, which requires a reason, prevents stock falling below reserved quantity, records an inventory transaction and writes an audit event. Order status changes must go through `update_order_status`; the function enforces the configured transition graph and cannot verify online payments.

After deployment, test `admin` and `customer` with dedicated non-production accounts. Verify route protection, RLS denial, image uploads, stock adjustments, order transitions and CSV exports before granting production access.

## Phase 4 commerce and fulfilment

The commerce foundation includes these historical migrations and Edge Functions.

- `202612060014_commerce_foundation.sql` adds trusted cart quotes, configurable shipping/tax, idempotent COD order creation, inventory reservations, cancellation and owner-only tracking.
- `202612060015_fulfilment_returns.sql` adds stock commit/release handling, manual shipment management, return/exchange eligibility and customer notifications.
- `202612060016_checkout_idempotency.sql` serializes duplicate checkout retries and restores coupon usage when an order is cancelled.
- `202612060017_cart_variable_fix.sql` removes PL/pgSQL name ambiguity discovered by the production schema linter.
- `create-order` is the authenticated checkout boundary and calls the seven-argument `create_order` PostgreSQL function.
- `generate-invoice` creates a private PDF from immutable order records and returns a five-minute signed download URL.

Configure legal identity, GST, invoice numbering, return window, shipping methods and active partner coverage using scoped Admin settings. Keep `cod_eligible` off for new storefront checkout. Authorized historical COD fulfilment remains available. Private invoice generation uses the order snapshot and requires approved business details.

The storefront payment and shipping contracts are documented in the [Cashfree configuration guide](FACTORY1800_CASHFREE_CONFIGURATION_GUIDE.md) and the [local delivery partner contract](FACTORY1800_LOCAL_DELIVERY_PARTNER_CONTRACT.md). Cashfree uses its established provider-backed reservation expiry and reconciliation path.

## Current repository baseline

- SQL migrations 001–081 contain the commerce, Vendor, Studio and core Admin foundations. Migrations 082–086 add Cashfree checkout, verification, recovery, refunds and reports.
- Migrations 087–091 preserve prior Shiprocket history. Migration 092 retires the integration and retains the historical booking holds. Migrations 093–096 implement manual city delivery, reverse pickup and delivery estimates. Migration 097 hardens Cashfree refund submission and preserves voided parcel tracking.
- Deploy the reviewed core functions together with their shared modules for an approved target. The core set is `create-order`, `generate-invoice`, `admin-staff`, `cashfree-checkout` and `cashfree-webhook`. Cashfree’s JWT setting delegates authorization to the handler. Checkout verifies the caller and role for the action, while webhook processing verifies the Cashfree signature and reads provider evidence.
- Inspect the actual migration ledger, Edge Functions, flags, Storage policies and Auth configuration for each target before a release. The Phase 5A results refer to disposable PostgreSQL and local browser fixtures.

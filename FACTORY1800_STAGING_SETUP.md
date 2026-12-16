# Factory1800 isolated staging setup

Local consolidation covers migrations through 048, with catalogue and Studio suites run against SQL models. Complete Supabase replay still requires the Seller Central baseline. Use synthetic accounts, local URLs, local object storage and a separate CLI work directory.

## Build the isolated stack

1. Use a pinned Supabase CLI, its Docker runtime and PostgreSQL 15 as configured in [supabase/config.toml](supabase/config.toml). Prepare a throwaway local copy with a unique `project_id` and free ports. Remove any copied `supabase/.temp` link state and keep the checkout’s existing environment files out of the copy. Core Supabase services must create `auth.users`, `auth.uid()`, `auth.jwt()`, `storage.buckets`, `storage.objects`, `storage.foldername()`, `extensions` and the standard roles before replay. Confirm `pgcrypto` and test-only `pgtap` availability.
2. Obtain the **authoritative, versioned Seller Central baseline**, including policy and grant DDL, triggers, constraints and helper functions, from the Vendor repository or its owners. The baseline includes `vendors`, `vendor_users`, `vendor_categories`, addresses, documents, agreements, bank accounts, listings and their media/variants, order/fulfilment and shipment tables, return cases, settlements, transactions, notifications, support and relevant attribute tables. Start with the dependency inventory in [VENDOR_DATABASE_MAPPING.md](VENDOR_DATABASE_MAPPING.md) and the read-only metadata queries under [supabase/vendor-rollout](supabase/vendor-rollout/). Those queries and the mapping are evidence aids, not schema installation files. The modeled audit schema is unsuitable for full staging.
3. Determine where the Seller baseline belongs in the combined migration history. Apply Admin 001–022 first where baseline FKs require storefront tables. Install required Vendor migrations before Admin 023. Run `psql -X -v ON_ERROR_STOP=1 -f supabase/staging/check_seller_baseline.sql` through an explicitly isolated local connection after this boundary. Its `55000` diagnostics identify missing relations, the membership RPC, an overlapping Admin installation, or the Storage compatibility prerequisite. Success confirms prerequisites only. Review baseline constraints and RLS separately. Reconcile any shared tables, functions, columns and migration version collisions against both repos before assembling the sequence. Do not replay an overlapping Seller schema dump on top of the Admin DDL. Stop first at an unresolved conflict.
4. In the disposable copy, assemble the checked ordering, then run a **local** `supabase start` and `supabase db reset --local --no-seed` once the migration set is ready. Use a known local database address for any separate `psql -X -v ON_ERROR_STOP=1` loads. Confirm the connection target and inspect `supabase_migrations.schema_migrations`. Run a second clean replay from an empty local volume to verify reproducibility. Import only the approved development seed if needed. Replay SQL with separate migration transactions, especially around enum changes. Resolve the blockers in the [audit](FACTORY1800_BACKEND_AUDIT.md) through reviewed forward changes before expecting the release suite to pass.
5. Generate public schema types from the running isolated database with `supabase gen types typescript --local --schema public` and use them to compare both clients. Record actual grants and policies for the legacy Seller relations. Verify effective signatures and definitions using `pg_proc`, `pg_get_functiondef`, `pg_policies`, `information_schema.role_table_grants` and column privileges while connected to the disposable database.

| Migration segment | Required local order |
| --- | --- |
| Admin foundation | 001–009, 010–020, 021–022 |
| Seller Central baseline | Canonical version sequence with its storefront prerequisites met, all prerequisites for 023 present |
| Admin verification and Seller operations | 023–029 |
| Custom Studio | 030–033 |
| Business identity, grievance, invoices, listing and SEO | 034–038 |
| Marketplace | 039–044 |
| Configured customization | 045 |
| Phase 14C corrections | 046 Studio Admin notifications, then 047 operational vendor authorization |
| Supplier archive download | 048 private PDF path resolver and the local `vendor-catalog-invoice` Edge Function |

## Environment and function requirements

| Scope | Configuration names and use |
| --- | --- |
| Admin and Storefront browser | `VITE_SUPABASE_URL`, `VITE_SUPABASE_PUBLISHABLE_KEY`. Use the isolated API and publishable key. Configure Seller Central to the same local Auth/API using its own repository’s variable names. |
| Edge runtime | `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`. Keep the service role in the isolated runtime only. Match its Auth issuer, API and Storage to the clients. |
| Edge cleanup and email | `CUSTOMISATION_CLEANUP_SECRET`. Optional email requires `STUDIO_EMAIL_RUNNER_SECRET`, `STUDIO_EMAIL_RELAY_URL`, `STUDIO_EMAIL_RELAY_TOKEN`, `STUDIO_STOREFRONT_ORIGIN`. Use a local mail sink/mock relay and keep outbox runner disabled until verified. |
| Optional Studio payments | `STUDIO_RAZORPAY_ENABLED`, `STUDIO_RAZORPAY_KEY_ID`, `STUDIO_RAZORPAY_KEY_SECRET`, `STUDIO_RAZORPAY_WEBHOOK_SECRET`, `STUDIO_STOREFRONT_ORIGIN`. The existing payment endpoint requires HTTPS for checkout callback origin. Keep disabled for a local-only run and exercise manual verified or synthetic webhook accounting. Any eventual provider sandbox test is separate. |
| Build and browser harness | `SEO_OFFLINE=1` for the offline production build. `E2E_BASE_URL`, `E2E_SUPABASE_REF`, `E2E_ENVIRONMENT=isolated`, `E2E_ALLOW_MUTATIONS=true`, `E2E_CUSTOMER_EMAIL`, `E2E_CUSTOMER_PASSWORD`, `E2E_ADMIN_EMAIL`, `E2E_ADMIN_PASSWORD` for the applicable browser tests. The isolated credentials and mutation flags should be scoped to the test process. |

Run functions locally via `supabase functions serve` from the disposable project, using a local env file if needed. Include `create-order`, `generate-invoice`, `vendor-catalog-invoice`, `customisation-quotation-pdf`, `studio-documents`, `studio-payments`, `studio-email`, `customisation-cleanup` and `submit-grievance` in the smoke list. Preserve each function’s configured JWT mode. The invoice endpoint uses `verify_jwt = false` and verifies each bearer with Supabase Auth inside the function. Other public-entry functions use caller checks, runner-secret checks or webhook verification as applicable. The `admin-staff` config is present without runnable source in this checkout. Provision test admins through trusted local Auth and `user_roles` tooling. Verify the `generate-invoice` default JWT behavior against the chosen CLI stack since the function has no explicit config stanza.

## Test identities

| Identity | Fixture and expected boundary |
| --- | --- |
| Admin | Confirmed local Auth user with `public.roles.code = 'admin'` linked by `user_roles`. Enroll TOTP and complete MFA to obtain AAL2. Capture a separate AAL1 session to test backend denial on sensitive Vendor and Studio operations. Admin belongs to neither test vendor. |
| Vendor A | Confirmed Auth owner with one `vendor_users` row for A. Complete Seller baseline onboarding with synthetic address, agreement, bank/evidence metadata and eligible catalogue category. Approve the account and category through the operations path. Add a separate member if exercising owner/member behavior. |
| Vendor B | Independent owner and account with its own documents, pickup address, eligible category and distinctive inventory and orders. Keep sessions isolated. Add a disallowed category fixture and a separate suspended vendor or suspend B after completing positive paths. |
| Customer 1 | Confirmed local account with own cart, browser session, dummy contact/address, Studio and return fixtures. Never share a primary Auth identity with the test Admin or a supplier. |
| Customer 2 and anonymous | Independent customer for access denial. An unauthenticated client for grant/RLS and storage checks. |

## Catalogue and Studio fixtures

- Create synthetic published products A1 and A2 assigned to Vendor A, B1 to B, and an unassigned Factory1800-owned product. A1 should have at least two active variants and one inactive variant, recognizable SKU, positive retail/supply values and different saleable quantities. Include a product in an unapproved category, an unpublished assigned item, an out-of-stock variant and one last-unit variant. Include an A→B product that both are eligible for, and one case B cannot take.
- Enable `cod_eligible` only in this isolated database, seed an active shipping method and optional coupon/tax fixture, and use unique idempotency keys. Prepare enough stock for same-vendor, cross-vendor, quantity-three, cancellation, reassignment and two-session checkout tests. Use a delivered/paid synthetic order outside `return_window_days` to test settlements separately from an in-window return case. Use unique manual receipt, refund and bank references. Configure `vendor_settlement_cycle_days` as needed. Drive checkout through the storefront Edge Function for E2E, and verify direct RPC privileges separately.
- Seed active Studio configuration, a published customizable product with `fixed_customer_price_paise` and a separate negotiated product or freeform request. Use quantity one for configured pricing. Prepare approved manufacturing capability/category and capacity for A and B. Use separate invitations for accept, decline, multiple quote versions, deadline expiry and pre-agreed supplier. Ensure the buyer authorizes one shared reference and retains one private file.
- Set fake business issuer details needed for document validation. Prepare an accepted customer quote, a current approved design, verified manual ledger advance and planned date, plus negative controls with missing design, short advance and an unapproved supplier. Add a QC template, progress issue, later-date extension, extra charge, passed and failed inspections, and a dispatched/completed Studio order for own-vendor statements.

## Private Storage

| Bucket class | Required setup |
| --- | --- |
| Public storefront assets | `product-images`, `category-images`, `collection-images`, `website-banners` via 007. Upload disposable images only. |
| Private storefront assets | `customer-avatars`, `invoices`, `return-attachments` via 007. Use UUID owner prefixes. Upload a disposable PDF as independent Admin into `return-attachments` and record it for Vendor A’s catalogue order. A requests its archive through the Edge Function. Check download bytes and filename, then retry after 60 seconds. B, unapproved A, a removed member, missing objects and a direct Storage request must fail. Check that the browser never receives a signer credential. Buyer invoices use `invoices`. |
| Separate Seller private storage | Provision private document and draft-media buckets as distinct test buckets. Use the final `admin_set_vendor_storage(documents text, media text)` RPC with AAL2 Admin and verify `vendor_document_bucket` and `vendor_product_media_bucket` are private settings. 028 expects `storage.buckets.versioning_status = 'DISABLED'` and rejects storefront-private bucket names. Check the real Storage dialect and no overlapping policies. Validate first path segment ownership using seller/vendor identifiers as defined by 028 and 029. |
| Private Studio and grievance storage | `customisation-references` (030), `customisation-workflow` (031), `customisation-manufacturing` (032), `customisation-settlement-proofs` (033), `grievance-evidence` (035). Verify MIME/size, object reservation, explicit sharing, expiry and no cross-vendor/customer read. The proof bucket is Admin-only. |

## Validation and cleanup

1. Run `npm run test:unit`, `npm run lint`, `SEO_OFFLINE=1 npm run build`, and `deno test --no-lock supabase/functions/vendor-catalog-invoice/request_test.ts`. Follow the [matrix](FACTORY1800_E2E_TEST_MATRIX.md) in dependency order. In the disposable stack run applicable pgTAP and canonical Seller tests, then run the Studio and catalogue assertion files with `psql -X -v ON_ERROR_STOP=1` against the explicitly verified local connection. Run [the catalogue concurrency test](supabase/tests/catalog_inventory_concurrency.sql) last in a separate disposable database over its Unix socket. This test commits fixtures for `dblink` and requires that database to be discarded after the run.
2. Open independent Admin, Vendor A, Vendor B and Customer browser contexts against the same isolated API. Execute the current Admin/Storefront and Seller Central suites against the fixture accounts. Record migration hashes, test IDs, actual SQLSTATEs, and browser evidence. Keep signed URLs, session tokens and bank/profile fields out of evidence.
3. Shut down the uniquely named local test stack when done. Keep its local volume for reproducing failures if necessary. Once the target is confirmed disposable, remove local volumes or reset only that test stack. Roll back transactional fixtures and discard the temporary env, storage and browser session files. Preserve redacted test results only. No migration or cleanup command should use a linked remote or a production URL.

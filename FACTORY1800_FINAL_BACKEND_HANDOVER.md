# Factory1800 final backend handover

Seller Central can wire two remaining actions against the local backend contract. **Edit available stock** uses the existing `confirm_catalog_assignment` RPC. **Download supplier invoice** uses the new `vendor-catalog-invoice` Edge Function and migration 048. The separate Windows repository was outside this change. Its V-01–V-04 corrections, successful build, 23 tests across nine files, zero lint errors and two warnings are reported by the Vendor team.

## Migration sequence and blockers

In a disposable Supabase stack, initialize compatible Auth, Storage, standard roles and `pgcrypto`. Apply complete files in lexical order, one migration boundary at a time.

| Segment | Effective role |
| --- | --- |
| 001–022 | Admin and storefront foundation, Auth and role model, inventory, checkout and private Storage policies |
| Seller Central baseline | Install the canonical versioned Seller schema, constraints, triggers, grants, RLS and helpers in dependency order before 023. Run `supabase/staging/check_seller_baseline.sql` before proceeding |
| 023–029 | Vendor review, operations, listing moderation, category verification, evidence and media compatibility |
| 030–033 | Custom Studio requests, quotations, manufacturing, commerce, payment ledger and notices |
| 034–038 | Business identity, grievance handling, invoices, listing disclosures and SEO |
| 039–044 | Catalogue assignments, inventory, fulfilment, finance, exceptions, returns and contribution reporting |
| 045 | Configured Studio price and pre-agreed supplier |
| 046 | Studio Admin notification role correction |
| 047 | Approved vendor operational membership and restrictive RLS |
| 048 | Service-role-only supplier invoice archive resolver. Serve `vendor-catalog-invoice` in the same isolated environment |

**B-01 remains open.** A clean local replay of the Admin repository reaches 023 and fails with `42P01` on `public.vendors`. The root cause is the missing Seller Central baseline. The local preflight detects this dependency with `55000`. The real Seller migration bundle and Storage compatibility are required for a complete clean replay, including the `storage.buckets.versioning_status` dependency in 028. [Staging setup](FACTORY1800_STAGING_SETUP.md)

**B-02 is corrected.** Migration 020 defines `app_role` with `customer` and `admin`. Migration 033’s notification trigger compared `roles.code` with the retired enum label `administrator`, causing `22P02` and rolling back valid Studio changes. Migration 046 replaces both comparisons with `admin` and retains the trigger attachments. Before/after regression evidence covers submission and configured-price acceptance. The five Studio suites also verify quote and design transitions, service requests and production gates. Real Auth and full staging remain pending. [Backend fix report](FACTORY1800_BACKEND_FIX_REPORT.md#b-02--studio-notification-trigger-used-a-retired-role)

## Assigned catalogue stock

Call `public.confirm_catalog_assignment(assignment uuid, quantities jsonb) → void`. Pass the current **assignment ID**, with a nonempty array containing one unique `{ variant_id: "<uuid>", available: 4 }` for every active variant on its product. Each value is an integer from 0 to 10,000,000. Use absolute available stock, the saleable units excluding reservations. The server sets on-hand to requested availability plus current reserved units.

The caller must be an authenticated member of the assignment’s approved vendor. The assignment must be active, its product non-archived, and its vendor eligible for the product’s exact approved category and evidence rules. The initial successful save confirms the assignment and notifies Admin. Repeat saves leave its confirmation timestamp intact. Stock updates lock the product and affected inventory rows. Checkout locks the same inventory rows before validating or reserving. A failed save rolls back across variants. Each changed variant writes a signed delta and the Auth actor to `inventory_transactions`, with `reference_type = 'vendor_assignment'` and the fixed note `Vendor confirmed available stock`. An unchanged quantity adds no movement.

The RPC returns no stock payload. Check the error, then reload `catalog_assignment_products(assignment_ids uuid[])` for current quantities. Failed eligibility or ownership on an existing assignment returns `42501`, an unknown assignment returns `P0002`, and invalid quantities or variants cause validation or conversion errors. Retail, supply and proposed prices have independent write paths. The Seller-created listing RPC `adjust_vendor_product_stock(target_product uuid, quantity_change integer, adjustment_reason text) → void` applies a nonzero signed delta to listing availability with a nonblank reason and separate movement history. It has no storefront variant or reservation connection. [Full inventory contract](VENDOR_INTEGRATION.md#inventory-write-contract)

## Private supplier invoice

Send an Auth bearer and `POST /functions/v1/vendor-catalog-invoice` with exactly `{"vendor_order_id":"<vendor_orders.id UUID>"}`. From a signed-in Supabase client invoke `supabase.functions.invoke('vendor-catalog-invoice', { body: { vendor_order_id: orderId } })`. HTTP 200 returns `{"signed_url":"<URL>","expires_in":60}` and `Cache-Control: private, no-store`. Open the URL promptly. The signed attachment is named `supplier-invoice.pdf`. The link grants access until expiry to whoever holds it.

Auth verifies the identity and the service-role-only `vendor_catalog_invoice_path(target uuid, actor uuid) → text` resolver requires approved membership of the vendor owning the catalogue-linked order. It looks up the archived object using the recorded path, checks its PDF metadata and private bucket, and returns the path only to the signer. The browser supplies no actor, bucket or path. Use the same 404 state for unapproved or foreign access, unknown or unlinked orders, and missing PDFs. HTTP 400 covers invalid or extra fields, 401 invalid or absent bearer, 405 invalid method, and 503 service failures. A missing PDF can coexist with invoice metadata because archive retention is a separate Storage issue. [Endpoint contract](VENDOR_INTEGRATION.md#signed-supplier-invoice-download)

## Vendor identity and permissions

The operational backend uses the authenticated user’s `vendor_users` row and current `vendors.status = 'approved'`. Pending verification, suspended and rejected users are denied the operational scope. Frontend route guards complement these checks. Admin paths use existing role or permission checks, with independent AAL2 authorization where the relevant RPC requires it.

| Surface | Approved owning vendor | Pending verification, suspended or rejected |
| --- | --- | --- |
| Assignments and inventory | Assignment read and scoped projection. Stock and pricing proposal require their own eligibility checks. Listing delta uses the listing owner check | Assignment projection and both stock write paths denied |
| Orders and shipping | Own catalogue orders, items, history and shipment reads. `catalog_vendor_status_change(target uuid, next_status text, note text = null) → void` permits `accepted`, `processing`, `ready_to_ship` in sequence. Factory1800 dispatch and delivery use Admin operations | Covered reads and status mutations denied |
| Studio | Own portal, invitation responses, quotations and authorized production actions | Portal and vendor production writes denied |
| Returns | Own linked cases and advisory response on eligible status | Covered reads and response denied |
| Finance | Own permitted transaction and settlement reads. Admin records external refunds, payout references and adjustments | Covered reads denied. Direct settlement, transaction and return writes restricted |
| Invoice | Approved ownership and existing archived PDF required at every signing request | No new signed URL |
| Onboarding and inbox | Own baseline membership scope | Own permitted account, evidence, notifications and support remain on their existing paths. Document corrections follow verification and state rules |

Existing Seller policies are still required for legacy relations and support paths. The local models cover the Admin-managed operational surface and inbox but do not certify every legacy RPC, upload or support workflow. Approved owners and members are both eligible where the RPC checks membership. [Vendor authorization](VENDOR_INTEGRATION.md#vendor-authorization)

## Custom Studio and returns

- `studio_vendor_portal(target uuid) → jsonb` uses the **vendor UUID**. Read `capabilities`, `categories` and `assignments`. Drive Custom Requests from the assignments, Quotations from `assignments[].quotes` with `latest_quote_id`, and Custom Production Orders from `assignments[].production`. Production appears once released and remains scoped to the selected supplier. Use the returned IDs and approved file projections.
- `studio_assignment_action(target uuid, operation text, payload jsonb = '{}') → jsonb` uses the **request UUID** and `payload.assignment_id`. An eligible vendor may accept, decline, ask a `question` or submit a `quote`. Quote revisions use `quote` again and append a version.
- `studio_production_action(target uuid, operation text, payload jsonb = '{}') → jsonb` uses the **production order UUID**. Vendor actions obey assignment, release, stage, inspection and payment gates. Dispatch and delivery require vendor fulfilment mode for a vendor caller. Admin controls production review and settlement posting. Payloads, response fields, allowed operations and examples are in the [Studio contract](CUSTOM_STUDIO_VENDOR_CONTRACT.md).
- `catalog_vendor_return_response(target uuid, response text) → void` uses the **vendor return case UUID**. It accepts `requested` and `vendor_review` only, and requires 3–2,000 characters after PostgreSQL `btrim`. A new response moves the case to `vendor_review`, logs it, and notifies Admin. An identical trimmed response is a no-op. Invalid text or state gives `P0001`, an absent or unlinked case gives `P0002`, and foreign or unapproved ownership gives `42501`. This is a supplier recommendation. Admin separately reviews, approves or records refunds. [Returns contract](VENDOR_INTEGRATION.md#return-response-and-private-invoice-access)

The reported V-01, V-03 and V-04 behavior aligns with these backend contracts. V-02 applies to Seller-created listings. The two remaining client actions are the assigned-stock editor and invoice download. Windows client runtime compatibility remains an isolated staging test.

## Notifications

Read `vendor_notifications` under the signed-in membership policies. Use `update({ read_at: new Date().toISOString() }).eq('id', notificationId)` to mark read or set `read_at` to null to mark unread. Migration 040 grants update only for that column. Vendor ownership, title, body, category where present, destination and other columns are protected. A foreign notification is hidden and a filtered update changes zero rows. Pending, suspended and rejected members retain own notifications. Per-user Studio notices use `notifications` and `mark_notification_read(notification_id uuid) → void`. Handle null vendor destinations with an inbox fallback. [Notification contract](VENDOR_INTEGRATION.md#vendor-notification-permissions)

## Edge Functions and environment

| Functions | Purpose |
| --- | --- |
| `create-order`, `generate-invoice` | Storefront COD checkout and buyer invoice |
| `vendor-catalog-invoice` | Vendor PDF download. Explicit Auth verification inside the function with gateway `verify_jwt = false` |
| `customisation-quotation-pdf`, `studio-documents` | Customer quote PDF and authorized financial PDFs, including vendor Studio settlement documents |
| `studio-payments` | Optional Studio hosted payment links and verified webhook accounting |
| `studio-email`, `customisation-cleanup`, `submit-grievance` | Optional email relay, expired-upload cleanup and grievance submission |

- Browser configuration in this repository uses `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY`. Configure Windows Seller Central to use the same isolated project using the variable names defined in that repository.
- Edge runtime uses `SUPABASE_URL`, `SUPABASE_ANON_KEY` and `SUPABASE_SERVICE_ROLE_KEY`. Only the server runtime receives the service-role credential.
- Cleanup uses `CUSTOMISATION_CLEANUP_SECRET`. Optional email uses `STUDIO_EMAIL_RUNNER_SECRET`, `STUDIO_EMAIL_RELAY_URL`, `STUDIO_EMAIL_RELAY_TOKEN` and `STUDIO_STOREFRONT_ORIGIN`. Studio Razorpay uses `STUDIO_RAZORPAY_ENABLED`, `STUDIO_RAZORPAY_KEY_ID`, `STUDIO_RAZORPAY_KEY_SECRET`, `STUDIO_RAZORPAY_WEBHOOK_SECRET` and `STUDIO_STOREFRONT_ORIGIN`. Use an HTTPS origin for provider checkout. `admin-staff` has config without runnable source in this checkout. [Staging setup and test environment](FACTORY1800_STAGING_SETUP.md#environment-and-function-requirements)

Catalogue customer checkout accepts COD when `cod_eligible` is enabled. Studio supports manually verified payment ledger entries and optional Razorpay payment links with verified events when configured. Automatic catalogue online checkout, carrier booking, payouts and provider refunds are outside the current workflow. Operators record independently confirmed collections, refund transfers, shipment references and vendor payments. Supplier-to-customer tax invoice issuance still relies on the actual seller’s workflow. The catalogue assignment contract covers fulfilment and stock, with no procurement or purchase-order operation.

## Local evidence and staging gates

- Native PostgreSQL reproduced the B-01 clean replay boundary. The catalogue suite passed 45 checks with modeled Seller policies, including cross-vendor access, approved status, invoice metadata and inbox permissions. Independent PostgreSQL sessions verified both checkout/stock lock orders, preservation of three reserved units, denial of a four-unit checkout after stock fell to two available, and unchanged prices.
- Five Studio suites passed 30 groups in a disposable SQL model. The invoice request suite passed six Deno tests with mocked dependencies and the Edge entry point type-checked. Admin/Storefront passed 15 unit tests, lint and offline production build. Vite reported a large-chunk warning.
- The staging gate needs the canonical Seller migration bundle and compatible Storage, live Auth and private PDF downloads with expiry, real legacy onboarding and support policies, and the three-app browser flows. Existing combined staging risks include checkout versus cart edits and post-handover cancellation. This local pass did not exercise hosted credentials, Storage binaries, payment providers or carrier integrations. [Test matrix](FACTORY1800_E2E_TEST_MATRIX.md) · [Release findings](FACTORY1800_BACKEND_AUDIT.md#findings-and-release-gates)

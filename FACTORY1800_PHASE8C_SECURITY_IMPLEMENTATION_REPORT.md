# Factory1800 Phase 8C-1B security implementation

Implemented the shared backend changes locally. Migration **056** introduces the replacement contracts. Migration **057** is the coordinated browser permission cutover. The linked database, migration ledger, Storage, Edge deployments and Windows Seller Central repository were left untouched.

## Reproduced access before cutover

On disposable PostgreSQL, an approved Vendor A session could read a synthetic buyer name, phone, address and instructions plus the raw legacy invoice reference on its own work row. It could also read its own bank's stored opaque value, bank verification reference and registered document path. The Phase 4 browser document locator confirmed the standalone path exposure. Vendor B's order and bank records stayed hidden from Vendor A. This demonstrates the distinction between row ownership enforced by RLS and sensitive columns exposed on an authorized row. The tests used synthetic data and made no inference about the encryption strength or content of existing bank values.

The general RLS test failed against the current role enum because it seeded `catalog_manager`. It also relied on a seeded catalogue count and expected a denied PostgreSQL UPDATE to raise an exception when RLS can instead affect zero rows. The repaired suite uses the current Admin/customer roles, opts into the pgTAP schema and seeds the specific records it asserts on.

## Implementation

| Source | Change |
| --- | --- |
| [056 additive migration](supabase/migrations/202612180056_vendor_security_projections.sql) | Added the typed `vendor_fulfilment_list`, `vendor_bank_accounts_status` and `vendor_save_bank_account` browser RPCs. Added the service-only `vendor_verification_document_signing_location`. Bank maintenance requires owner membership, validates and encrypts input server-side with the versioned Vault key, masks output, serializes updates and resets verification on replacement. Prior bank evidence references stay in browser-inaccessible history and are excluded from legacy product-media lookup. |
| [057 cutover migration](supabase/migrations/202612180057_vendor_security_browser_cutover.sql) | Revokes the broad table grants and column grants that can survive them. Re-grants operational allowlists and RLS-scoped account fields. Restricts membership writes to first-owner bootstrap, removes browser bank and verification table access, revokes the old document locator RPCs and requires the signer for registered verification originals. Keeps scoped address, agreement and initial category flows. |
| [Verification signer](supabase/functions/vendor-verification-document/index.ts) and [function config](supabase/config.toml) | Auth verifies the exact bearer token before the handler supplies identity and assurance level to the service-only locator. The handler accepts an evidence UUID and side and returns a short-lived signed URL and MIME type. Cross-tenant and missing objects receive the same denial. |
| [Admin client](src/services/vendorAdmin.ts) and [verification](e2e/vendor-verification.spec.ts) / [Admin](e2e/vendor-admin.spec.ts) fixtures | Admin original preview and download use the signer. The browser no longer asks for the bucket or standalone object path. |
| [General RLS](supabase/tests/rls.test.sql), [sensitive access](supabase/tests/vendor_security.test.sql), and [signer tests](supabase/functions/vendor-verification-document/request_test.ts) | Repaired role coverage and exercised effective grants, ownership, session assurance, storage, bank encryption/maintenance and private signer authorization. Existing category, dataset, assignment and commercial SQL fixtures were updated where they depended on direct document writes or removed projections. |

### Permission boundaries and existing contracts

- Fulfilment uses `vendor_operational_member` and exact Vendor work IDs. Approved members get product, variant, quantity, historical agreed supply price, preparation days from the referenced assignment, managed pickup milestones and status history. Buyer contact and address, instructions, private invoice locations, customer order keys and internal inspection fields stay out of browser work records. The existing Vendor status, delay, stock and advisory return commands retain their own authorization. Checkout allocation and the customer's owner-scoped order and tracking paths are intact.
- Existing Phase 4 status, upload, registration, evidence review and submission commands retain their responsibilities. Bank display has its own masked projection. The write-only bank routine records an event without bank data, resets verification and rejects stale revisions. Legacy values are preserved until the account owner replaces them. An external payment processor must use its own trusted integration. No decryption endpoint was added.
- The private verification signer checks actual evidence ownership. Admin callers require AAL2 and independent scope. Eligible non-approved Seller members retain verification reads and support. Existing Phase 7 attachment and Phase 5/6 supplier invoice and settlement actions keep their specific authorization. Restricted Admin fulfilment and finance RPCs still carry the references their authorized file actions use.
- The cutover retains narrow direct order/item/status/shipment/return projections for operational filters or counts. It blocks wildcard/direct sensitive reads, old document locator calls and unauthorized writes. Account creation and own first-owner membership remain available. Changes to Vendor workflow status/completion go through Phase 4 commands. The category guard still sees an account's scoped approval date.
- These changes target the sampled Browser grants and active application contracts. Shared staging must compare inherited grants and standalone views/functions against the canonical Seller baseline before enabling the cutover. [Seller contract](FACTORY1800_PHASE8C_SECURITY_VENDOR_CONTRACT.md)

## Validation

**Verified denials.** Anonymous access, foreign Vendor records, operational reads by pending/rejected/suspended accounts, cross-customer orders, AAL1 Admin review/finance calls, self-review signing, direct sensitive columns, unauthorized browser writes, old locator execution, arbitrary object identifiers and stale bank updates all have positive denial assertions.

**Verified legitimate access.** Each approved Vendor reads its own fulfilment. New users can bootstrap their owned draft and update progress. Pending, rejected and suspended users can use own onboarding and support. Customers retain own delivery information. AAL2 Admin can review authorized records. The service can sign scoped files for an independent Admin and eligible Seller. Account owners can add or replace encrypted banking data; replacement preserves the old object's access protection.

Validation used a fresh version-ordered replay of migrations 001–057 on local PostgreSQL with synthetic Supabase Auth, Storage and the inherited Seller baseline. Several inherited Seller policies were reconstructed using prior audit metadata and local fixtures. This is a disposable test baseline. The managed Auth/Storage services, Vault lifecycle, Windows app and exact linked policy/grant equivalence require shared staging acceptance.

- Production build and lint passed. Vite emitted the existing bundle-size advisory.
- 32 Vitest tests, 13 signer handler tests and 30 Chromium browser fixture tests passed. Chromium intercepted backend responses and file bytes.
- All 18 SQL regression files passed after cutover, including the 17-assertion general RLS suite, the sensitive-data suite and the 16 existing feature suites. All six concurrency suites passed in separate clones for stock, commercial offers, category review, supplier invoices, settlement payment and support.
- `git diff --check` passed.

## Coordinated staging rollout

1. Get the Windows dependency manifest and confirm every direct path against the new projections, especially orders/shipping, returns, legacy invoices, onboarding documents and bank writes. The manifest named in the brief was absent here. The [Phase 8B Seller audit](FACTORY1800_PHASE8_SELLER_AUDIT.md), [cross-portal gap matrix](FACTORY1800_PHASE8_CROSS_PORTAL_GAP_MATRIX.md), and [Admin readiness audit](FACTORY1800_PHASE8_BACKEND_READINESS.md) informed the mapping.
2. Reconcile the missing 048–055 ledger entries against the linked object's definitions, policies, and grants under the separately approved staging plan. Validate the baseline and both clients there.
3. Apply only **056**, provision the inaccessible-to-browser Vault key `vendor_bank_encryption_v1`, check the existing external bank-payment consumer's compatibility, and deploy the signer. Validate real file bytes and expired URLs. Review log settings so request bodies carrying bank numbers stay out of diagnostics.
4. Release Seller and Admin clients and run acceptance before applying **057** as a separate release operation. Allow time for stale clients to refresh. If coordinated rollout requires a maintenance interval, pause the affected Seller and Admin forms. Wait for old short-lived URLs to expire when testing the cutover. Keep the restrictive grants in place during a forward fix.
5. Run the role matrix and regressions again using the actual staged projects. The historical audit's remaining deployment checks, including the separate support and legacy invoice signers, still apply.

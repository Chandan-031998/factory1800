# Phase 3 Cashfree payment gateway implementation

**Local verification complete. Actual Cashfree sandbox and authorized Supabase staging acceptance are blocked.** The runtime targets Cashfree Sandbox. Checkout and refund initiation require separate server and database opt-ins.

## Catalogue checkout and fulfilment

- Checkout offers Cashfree for approved platform-owned products on configured shipping methods. The server checks the destination PIN, verifies the buyer, recalculates the Phase 2A quote in paise, snapshots ownership and billing and shipping terms, and reserves stock and coupon usage in the same transaction that writes the pending order. Cash on Delivery uses its existing entry points.
- The private payment intent stores a stable merchant order reference. If the provider call times out, the next attempt looks up the same reference and reuses the same idempotency key. Hosted Checkout runs through Cashfree’s JavaScript v3 SDK in sandbox mode. The return screen reads the backend and supports retry or provider-backed cancellation. [Cashfree Hosted Checkout](https://www.cashfree.com/docs/payments/online/web/redirect)
- Cashfree webhooks authenticate the exact raw bytes and register each delivery before fetching provider data. The verifier serializes capture and expiry against the same local order. A matching capture confirms the order and becomes the payment proof required for Phase 2B shipping. Late, unexpected and additional captures enter the finance exception queue with genuine INR receipts preserved.
- Admin Customer Payments shows expected and received values, attempt and refund history, provider references and exceptions. The Dashboard and financial CSV expose Cashfree collections and pending refunds separately. A separate opt-in imports Cashfree’s merchant-level settlement summaries with bank references, fees, taxes and net adjustments. Order-level matching and refund or other adjustment breakdowns require merchant reconciliation. [Cashfree Get All Settlements](https://www.cashfree.com/docs/api-reference/payments/latest/settlement-reconciliation/get-all-settlements)
- AAL2 Admins can reserve refunds for full unshipped cancellations or inspected item returns. Accepted payment and return caps are enforced under the order lock. Only a verified refund status read posts the ledger record. The existing customer order page exposes the amount, payment reference, refund status and receipt or invoice links at their applicable milestones.

## Changed files

| Area | Files |
| --- | --- |
| Database | Migrations 082–086 and [SQL fixtures](supabase/tests/core_phase3_cashfree.sql) |
| Provider and Edge | [Adapter](supabase/functions/_shared/cashfree.ts), [server orchestration](supabase/functions/_shared/cashfree-server.ts), [checkout](supabase/functions/cashfree-checkout/index.ts), [webhook](supabase/functions/cashfree-webhook/index.ts), [adapter tests](supabase/functions/_shared/cashfree_test.ts), [webhook fixture](supabase/functions/cashfree-webhook/index_test.ts), [Edge configuration](supabase/config.toml), [.env.example](.env.example) |
| Customer | [Checkout](src/pages/Checkout.tsx), [return](src/pages/CashfreeReturn.tsx), [order detail](src/pages/CustomerOrderDetail.tsx), [routes](src/App.tsx), [payments service](src/services/cashfree.ts), [order service](src/services/orders.ts) and [browser fixtures](e2e/cashfree-checkout.spec.ts) |
| Admin | [Payments](src/pages/admin/CashfreePayments.tsx), [workspace](src/pages/admin/AdminWorkspace.tsx), [return detail](src/pages/admin/vendors/CatalogReturnDetail.tsx), [Dashboard](src/pages/admin/AdminOverview.tsx), [Reports](src/pages/admin/AdminReports.tsx), [Admin data](src/services/adminData.ts) and [database types](src/types/database.types.ts) |

See the [database manifest](FACTORY1800_PHASE3_DATABASE_CHANGE_MANIFEST.md), [payment contract](FACTORY1800_CASHFREE_PAYMENT_CONTRACT.md), [configuration guide](FACTORY1800_CASHFREE_CONFIGURATION_GUIDE.md), [acceptance evidence](FACTORY1800_PHASE3_ACCEPTANCE_REPORT.md) and [release gates](FACTORY1800_PHASE3_RELEASE_READINESS.md).

---

# Phase 3 commercial quotations implementation report

Baseline `840a374`. Scope covers VEN-022, VEN-023 and VEN-024 in the Admin and shared backend repository.

## Completed

| Scope | Change |
| --- | --- |
| VEN-022 | Added a Vendor-scoped shared API for initiating independent commercial catalogue quotations, handling authorized responses, and keeping the existing quick assignment price proposal contract. Admin receives Vendor-initiated offers in the new workspace with latest author and response responsibility. |
| VEN-023 | Upgraded `/admin/vendors/quotations` with inbox tabs, actual counts, pagination, search and vendor/date filters. The Admin editor supports an approved supplier, eligible dataset or catalogue lines, exact INR inputs, indicative totals, private and shared notes, draft, preview and send. The workspace links separately to Custom Studio and legacy custom-request quotations. |
| VEN-024 | Added counteroffers, revision requests, acceptance, rejection, withdrawal, effective expiry, immutable sent versions, side-by-side comparisons, activity, and version-specific printable documents. Explicit application through 050 records accepted line and assignment identities and requires reconfirmation for material changes. Variant-specific quotes remain negotiable, with product-wide application disabled. |

Quotation acceptance records a bilateral decision only. Assignment application is explicit and uses the existing supplier eligibility, assignment replacement and reservation rules. A conflicting price on an accepted agreement or on the resulting active assignment is blocked through quick proposals. Legacy quick proposals can still be resolved on ordinary assignments and declined when conflicting.

## Files and migration

- [Migration 051](supabase/migrations/202612180051_commercial_supply_quotations.sql) adds separate commercial headers, versions, lines, events, internal notes, application links and request replay records. It preserves the existing quick proposal signatures and scopes Vendor reads and mutations to approved membership.
- [Admin routes](src/App.tsx), [workspace](src/pages/admin/vendors/CommercialQuotes.tsx), [editor](src/pages/admin/vendors/CommercialQuoteEditor.tsx), [printable document](src/pages/admin/vendors/CommercialQuoteDocument.tsx), [money helpers](src/pages/admin/vendors/commercialQuoteMoney.ts), [service](src/services/commercialQuotes.ts) and [database types](src/types/database.types.ts). The legacy landing remains at `/admin/vendors/quotations/legacy`.
- [SQL suite](supabase/tests/commercial_supply_quotations.test.sql), [browser suite](e2e/commercial-quotations.spec.ts) and [unit tests](src/pages/admin/vendors/commercialQuoteMoney.test.ts).
- [Vendor contract](FACTORY1800_PHASE3_VENDOR_CONTRACT.md) and a new addendum in [Vendor integration](VENDOR_INTEGRATION.md).

## Validation and release gate

- Build, lint and 21 unit tests passed, including exact decimal conversion and bounded total arithmetic. The build completed the existing read-only public sitemap step and reported the pre-existing bundle size warning.
- The disposable PostgreSQL model used the repository's Admin migrations and modeled Seller roles, Storage metadata/policies and baseline tables. The SQL tests covered both initiators, multiple lines, private draft and internal-note boundaries, vendor isolation, rejection of unauthorized/unapproved/MFA1 access, bilateral responses, revision request, withdrawal, expiry, self and superseded offer denial, replay, notifications, assignment application, and existing order-price and reservation preservation. A two-session test observed a counteroffer wait on acceptance and then fail stale. Phase 1 dataset, Phase 2 catalogue-source/stock, and earlier Vendor order SQL suites also ran on the Phase 3 model.
- **30 fixture-backed browser tests passed** using intercepted Auth, PostgREST and Storage, including three commercial UI tests and Vendor and Studio regression suites. Chromium generated a PDF from the exact accepted printable version. These tests do not establish Seller Central production integration.
- The Admin development server is running at [http://192.168.29.192:5173/admin/vendors/dashboard](http://192.168.29.192:5173/admin/vendors/dashboard), which returned HTTP 200. The commercial workspace is [available at this route](http://192.168.29.192:5173/admin/vendors/quotations) and requires 051 on the connected backend. With 051 missing, the commercial section reports the dependency and the separate legacy/Studio navigation remains reachable.
- Linked read-only history showed 47 recorded matches. Objects from 048, 049 and 050 were present although those versions were absent from the recorded history. Checking a subset of objects does not establish full migration equivalence. Reconcile the history separately after comparing definitions and grants. The dedicated private product-media setting did not resolve to a private configured bucket. Canonical shared staging workflows remain unverified. No changes were applied to the linked backend, Storage or production.
- `FACTORY1800_PHASE2_SELLER_IMPLEMENTATION_REPORT.md` and `FACTORY1800_CROSS_PORTAL_GAP_MATRIX.md` were absent from this checkout. No Windows repository changes or real cross-portal staging runs were made.

## Limitations and Windows handover

Printed quotations use the browser's Print / Save PDF. PDF object storage or a public document URL is unnecessary. Outstanding expiry is derived at read and mutation time. Quotations cannot apply variant-specific terms using the current product-wide assignment contract. A linked approved dataset version is required to apply a dataset-only line. An offer whose exact catalogue assignment baseline changed requires new terms rather than silent repricing. Identical terms can reuse an existing confirmation.

Use the [exact RPC and acceptance contract](FACTORY1800_PHASE3_VENDOR_CONTRACT.md) to implement the following on Windows:

1. Build an isolated project from the canonical Seller baseline and migrations through 051. Validate original media handling and the accepted assignment flows from Phases 1 and 2. Review the linked 048–050 drift separately before any authorized rollout.
2. Add Supplier Commercial Quotations list, scoped detail, editor, private drafts and immutable sent versions at `/commercial-quotations/<quotation-uuid>`. Keep existing Studio supplier and customer pages separate. Drive the actions from the response responsibility and latest version. Use exact paise and stable request UUIDs for replay.
3. Route quotation notifications to the scoped detail and render printable sent versions from their shared projection. Follow application outcome to existing assigned products and confirmation controls. Show variant-mapping and missing provenance limitations explicitly.
4. Validate two actual approved Vendor accounts, one suspended account, an MFA-enabled Admin, and two opposing clients racing acceptance/counteroffer in staging. Check no commercial action creates a purchase order, customer order, invoice, payable, or inventory addition on its own.

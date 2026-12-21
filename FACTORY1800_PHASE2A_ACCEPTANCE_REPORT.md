# Factory1800 Phase 2A acceptance report

**21 December 2026 · Local acceptance only**

The complete migration chain through 071 replayed on disposable PostgreSQL over a Unix socket, using synthetic Auth, Storage and Seller baseline definitions. No project database was connected. Browser checks used Chromium and an inert Supabase hostname with fixture responses. No real payment, shipment, notification or vendor onboarding occurred.

## Acceptance matrix

| # | Acceptance case | Expected | Actual | Evidence level |
| --- | --- | --- | --- | --- |
| 1 | Last unit, two concurrent buyers | First committed reservation wins; second gets unavailable; one unit held. | PASS. Independent database sessions waited on the inventory lock and one hold remained. | Disposable PostgreSQL |
| 2 | Last coupon redemption | The second committed attempt cannot exceed total coupon quota even on different inventory. | PASS. Second session waited on the shared coupon row and rejected; one usage recorded. A subsequent request with the global quota still open was denied by the per-buyer limit. | Disposable PostgreSQL |
| 3 | Price changes after quote | Old terms reject without purchase; reviewed terms determine lines, totals and tax. | PASS. Stale quote rejected, recomputed quote booked, line subtotal and allocated nonzero tax matched. | Disposable PostgreSQL |
| 4 | Identical repeat, lost response and reload | Existing order returned, original key reused and one order/reservation set. | PASS. RPC replay returned same ID. Chromium reused the same key after reloading an interrupted checkout. | Disposable PostgreSQL and mocked Chromium |
| 5 | Conflicting key reuse | Changed address or quote terms produce controlled conflict. | PASS, including a changed total and a different normalized shipping address. | Disposable PostgreSQL |
| 6 | Invalid or foreign customer address | Reject malformed PIN and another buyer's saved ID. | PASS. Both rejected before order creation. | Disposable PostgreSQL |
| 7 | Cancellation and single release | A repeat cancellation leaves stock unchanged and one release ledger event. | PASS. The winning last-unit order was cancelled twice and recorded one release. | Disposable PostgreSQL |
| 8 | Unauthorized order change | Buyer cannot mutate order directly or call staff transition; warehouse AAL1 denied. | PASS. Buyer update/RPC and warehouse AAL1 were denied, AAL2 allowed the operational transition. | Disposable PostgreSQL |
| 9 | Dispatch evidence and payment | Unsupported payment and missing platform parcel fail; no delivery before dispatch. | PASS. Prepaid pending, absent carrier parcel and early delivered calls rejected. Existing vendor children retain handover checks. | Disposable PostgreSQL |
| 10 | Duplicate stock commitment | One sale ledger entry per active line and no double stock decrement. | PASS. Repeated shipment confirmation produced one stock movement per line. | Disposable PostgreSQL |
| 11 | COD delivery | Delivered and payment remains pending until authorized collection. | PASS. Warehouse could not record payment. Admin recorded COD and replayed its reference idempotently. | Disposable PostgreSQL |
| 12 | Unauthorized or unproven refund | Catalogue staff cannot record a refund; refunded order status requires full completed evidence. | PASS. Catalogue actor denied, partial refund could not mark order fully refunded, verified full refund allowed. | Disposable PostgreSQL |
| 13 | Reporting | Pending COD, verified COD, paid, partial/full refunds, cancelled order and cancelled item reconcile. | PASS. Fixture matched gross INR 268.24, refunds INR 13.00, net INR 255.24, COD INR 238.24 and expected pending/cancelled totals. Cancelled line excluded. | Disposable PostgreSQL |
| 14 | Cross-customer and anonymous access | Other buyer cannot read order/lines or cancel. Private invoice obeys owner and staff assurance. | PASS. Other buyer denied, anonymous invoice hidden, buyer own invoice and object visible, AAL1 staff invoice hidden and AAL2 staff read allowed. Edge signed-link or actual Storage gateway access NOT VERIFIED. | Disposable PostgreSQL for policies |
| 15 | Vendor assignment and inventory protection | Platform checkout has no vendor child; supplier eligibility, stock protection and mixed workflow preserved. | PASS. Platform checkout allocated no vendor rows. Existing mixed workflow passed after recording its platform parcel. Existing vendor concurrency suite passed. | Disposable PostgreSQL |
| 16 | Custom Studio regression | Existing buyer and Studio commerce logic still passes without provider changes. | PASS. Existing Phase 2–5 and configured-price SQL suites passed; Studio Chromium fixtures passed including draft, attachments, submission and cancellation. Live gateway NOT VERIFIED. | Disposable PostgreSQL and mocked Chromium |
| 17 | Staff navigation | Warehouse can reach permitted order pages and cannot open payment/vendor pages; report-only staff see reporting access. | PASS. Verified through local route-mapping unit tests. Deployed scoped-role provisioning and MFA provider NOT VERIFIED. | Vitest |

## Build and execution

| Check | Result |
| --- | --- |
| Migration replay | PASS, repository migrations 001–071 on a disposable PostgreSQL baseline with synthetic Supabase schemas and Seller baseline. Existing role and grant definitions were exercised in SQL. Real Supabase PostgREST schema cache and API exposure remain unverified. |
| Added SQL checks | PASS, core Phase 2A suite. Test program requires a local Unix socket and a database named fact18_phase2a_*. Existing regressions passed for vendor operations, vendor inventory concurrency, Studio Phase 2–5 and configured price. |
| Lint and TypeScript | PASS. |
| Vitest | PASS, 34 tests across 13 files. |
| Production-mode frontend compilation and offline SEO | PASS using a fixture URL and temporary output. Offline SEO created 19 indexable URLs/30 snapshots with no catalogue products. Vite flagged a minified chunk above 500 kB. |
| Existing mocked Chromium validation | PASS, 13 tests across checkout retry, Custom Studio, Admin banner editor and Admin product editor, including mobile fixtures. |
| Authorized isolated staging, production, provider, real warehouse workflow | NOT VERIFIED. No authorized staging environment was exercised. Do not infer remote acceptance from PostgreSQL or browser fixtures. |

During test development, the disposable replay surfaced a PL/pgSQL variable reference and a SQL alias error. Both were corrected. The vendor mixed-order fixture initially omitted the platform shipment now required by the workflow; it was updated to assert the rejection and then record a valid parcel. That suite uses its own disposable dataset so contribution totals are independent of the new core financial fixtures.

## Phase 2B readiness

**Locally ready for an authorized staging acceptance run.** Before opening the pilot, verify staging migration parity and applied grants, PostgREST overload discovery, Edge authentication/errors, cross-session document access, earlier records with missing reservation/dispatch evidence, vendor assignment cohorts, checkout reload on a real browser session and staff MFA. Finance and operations should reconcile synthetic orders, receipts, refunds and parcel transitions before Phase 2B is accepted. Real warehouse QC and packaging, Cashfree, Shiprocket, Vendor activation and production release remain separate approvals. Phase 2B has not begun.

# Factory1800 Phase 6 implementation report

Phase 6 adds Admin settlement selection, financial summaries, external payment recording, invoice reconciliation, disputes, and scoped settlement statements and payment advice. The backend supports the corresponding Seller reads and questions.

## Audit and implementation

| Existing capability | Phase 6 result |
| --- | --- |
| Catalogue settlement builder in 041 | Existing period-wide builder retained for compatibility. The new workflow previews and selects exact fulfilment IDs, locks the vendor and source orders, and posts to the existing unique order-scoped earning key. |
| Old processing/completed workflow | The legacy API still supports old statements. New statements require the Phase 6 workflow. Payments record actual full net paise, method, payment date and unique external bank reference. Optional proof is held in private Storage. |
| Adjustments and returns in 042–044 | New creation and unpaid review reuse the signed, reasoned adjustment posting. Existing return and paid/delivered checks filter eligibility and are reassessed before confirmation. Customer COD, customer refunds and vendor settlement payment stay separate. |
| Existing settlement status and coarse statement | New paged list includes amount cards from eligible fulfilments and authorized ledger/settlement data. Detail supplies line snapshots, known exact balance, payment history, downloadable CSV and printable statements/advice. Legacy statements preserve missing exact amounts and quantities as unknown. |
| Invoice associations from 053 | The reconciliation action records the exact approved invoice version, linked order coverage and agreed vs price-matching amount. It records no additional earning, payment or supplier invoice. |
| Disputes and handover | A Vendor can open a scoped question. It holds unpaid funds until an authorized Admin resolves it. Both parties receive the permitted history and inbox references. Completed payments retain their original confirmation. |

The sole payable sources remain `vendor_transactions` and `vendor_settlements`. Phase 6 uses complete fulfilments and the existing one-statement constraint for each exact vendor/period. Partial payment, settlement reversals and zero-payable liquidation remain business and ledger design decisions. Reviewers record payments already completed externally. Older completion records may carry a reference even when exact amount, method and date are unavailable.

## Files, routes and security

- [Migration 054](supabase/migrations/202612180054_catalog_settlement_reconciliation.sql) adds settlement revision and payment metadata, historical item snapshots on earning rows, private proof policies and five authenticated RPCs. Reuses the existing actor-bound request store, audit log, unique bank reference, earning uniqueness, recipient inboxes and AAL2 independent Admin authorization.
- [Admin routes](src/App.tsx), [list and creation workflow](src/pages/admin/vendors/VendorSettlements.tsx), [settlement and payment review](src/pages/admin/vendors/VendorSettlement.tsx), [private statement export](src/pages/admin/vendors/settlementFiles.ts), [RPC service](src/services/catalogSettlements.ts), [database types](src/types/database.types.ts), [vendor picker](src/pages/admin/vendors/SupplierInvoices.tsx), and [legacy navigation](src/pages/admin/vendors/VendorOperations.tsx).
- Admin paths are the [Payments & Settlements workspace](http://192.168.1.38:5173/admin/vendors/settlements), `/new`, `/:id`, `/:id/statement`, `/:id/payment-advice`, and `/legacy`, relative to `/admin/vendors/settlements`.
- [SQL lifecycle and concurrent payment fixture](supabase/tests/catalog_settlements_v6.test.sql), [browser fixture](e2e/catalog-settlements.spec.ts), and [statement download unit tests](src/pages/admin/vendors/settlementFiles.test.ts).
- [Vendor contract](FACTORY1800_PHASE6_VENDOR_CONTRACT.md) and [Vendor integration addendum](VENDOR_INTEGRATION.md) cover exact RPCs and input/output fields, scope and permitted states, proof and document access, payout limits, notifications and Windows acceptance.

Admin access requires administrator rights, MFA at AAL2 and independent review of the selected vendor. Seller access requires approved membership of the owning vendor. Protected writes stay server-side. Payment confirmation validates exact amount, method, independent date, new reference and an affirmative external confirmation. Proof registration uses a settlement and actor-specific private object. The row lock, optimistic revision, idempotent key and database uniqueness prevent concurrent or duplicate confirmation. Invoice links and statement downloads reuse the authorized projections.

## Local verification and staging

| Check | Local result |
| --- | --- |
| Build and lint | Passed. The production build emitted the existing bundle-size advisory. |
| Unit | 30 tests passed across 11 files, including exact CSV amounts and protection against formula cells. |
| Browser | 31 Chromium fixtures passed, including settlement creation, paise reconciliation, external bank confirmation and payment advice download. |
| SQL | 15 Phase 6 lifecycle checks, two concurrent-payment checks, and 124 regression checks passed. |

Migration 054 was applied to a disposable PostgreSQL copy with the modeled Seller baseline and migrations through 053. SQL included settlement creation, duplicate earnings and payment reference prevention, partial payment denial, scoped reads, MFA, private proof checks, invoice and dispute history, notifications, and the catalogue order/return regression. The concurrent payment fixture uses separate connections against a dedicated clone, waits on a held row lock and confirms only one notification and payment event.

The browser suites intercept Auth, RPC and Storage requests. They exercise real frontend navigation and downloads, while the SQL fixtures exercise database and Storage metadata policies. Shared Seller staging still needs actual Storage upload and download, two-tenant Auth sessions, approved invoice and reconciliation fixture data, and end-to-end Vendor notifications. The Admin server remains bound to port 5173. The current LAN address is 192.168.1.38. The workspace, creation form and legacy view each returned HTTP 200. The local Admin server uses its configured backend. The new data requires migration 054.

The earlier Phase 5 linked inventory remains the latest hosted check in this workspace. It reported ledger entries through 047, schema/history differences for 048–052, an unavailable legacy invoice Edge Function deployment, and unset dedicated product media. The local dependency order is 048 legacy download resolver, 049 datasets, 050 source/assignment, 051 quotations, 052 verification and idempotent commands, 053 approved supplier invoice snapshots, then 054 settlements. Reconcile actual schema and migration history on approved shared staging before deployment. Phase 6 used local database writes only.

The Windows Seller checklist covers list and filter parity, scoped detail, exact confirmed balances, Vendor question submission, payment-advice generation from authenticated data, and deep links. See the [Phase 6 Vendor contract](FACTORY1800_PHASE6_VENDOR_CONTRACT.md).

# Factory1800 Phase 5 implementation report

Phase 5 implements VEN-036 through VEN-038 in the Admin application and shared database contract. It covers received invoice recording, Vendor submissions, verification, correction and read-only reconciliation. VEN-039 remains an issuance authority and business design decision. The Windows Seller UI and shared staging acceptance are pending.

## Delivered features

| Audit item | Delivery |
| --- | --- |
| VEN-036 | Admin records a received supplier invoice with header fields, exact reported amounts, optional supplier tax identity, one or more eligible fulfilments, protected notes and an original private PDF. The legacy order-slot archive remains accessible. |
| VEN-037 | Admin has an authorized invoice list with search, status/date/vendor filters, 25-row pages and actual claim summaries. Detail shows allocations, agreed vs reported amounts, approval history, the approved version and live association with existing earnings or settlements. Corrections and post-approval issue flags retain the submitted evidence. |
| VEN-038 | The Seller API supports authorized drafts, submission, corrections, immutable submitted versions and version-specific private PDF signing. The service-only legacy resolver and order-based Edge Function behavior remain compatible. |
| VEN-039 | The Vendor contract documents required supplier authority, issuing entity, invoice series responsibility, tax/credit handling, retention and business ownership before an issuance design can be authorized. |

## Changes and routes

| Area | Files and entry points |
| --- | --- |
| Admin | [SupplierInvoices.tsx](src/pages/admin/vendors/SupplierInvoices.tsx), [SupplierInvoice.tsx](src/pages/admin/vendors/SupplierInvoice.tsx), [SupplierInvoiceEditor.tsx](src/pages/admin/vendors/SupplierInvoiceEditor.tsx), and [App.tsx](src/App.tsx). Routes are `/admin/vendors/vendor-invoices`, `/new`, `/:id`, `/:id/print/:version`, and `/legacy` under the invoice route. |
| Shared service | [supplierInvoices.ts](src/services/supplierInvoices.ts), [database.types.ts](src/types/database.types.ts), and [invoiceAmounts.ts](src/pages/admin/vendors/invoiceAmounts.ts). |
| Shared backend | [202612180053_supplier_invoices.sql](supabase/migrations/202612180053_supplier_invoices.sql). Six RLS-protected invoice relations, unique active item allocation and normalized supplier-number indexes, private PDF bucket and scoped policies, and six authorized RPCs. Phase 4’s actor-bound replay store is reused. |
| Legacy compatibility | The legacy list continues to use the existing operational projection and vendor order details. The order-slot recorder remains available, with an overlap guard for structured claims. The service-only resolver and [vendor-catalog-invoice](supabase/functions/vendor-catalog-invoice) function keep their existing signatures. |
| Validation | [supplier_invoices.test.sql](supabase/tests/supplier_invoices.test.sql), [supplier-invoices.spec.ts](e2e/supplier-invoices.spec.ts), [invoiceAmounts.test.ts](src/pages/admin/vendors/invoiceAmounts.test.ts). |

## Backend audit and design decisions

- The existing 044 recorder uses `vendor_orders.vendor_invoice_number`, `vendor_invoice_path`, and `vendor_invoice_received_at`. It writes one order slot, logs path replacement with a reason and uses administrator-scoped paths in private `return-attachments`. The 048 resolver validates an approved vendor member, an existing catalogue order slot and its actual private PDF. Its Edge Function authenticates the caller and issues a 60-second download URL. These remain the legacy path. The structured invoice archive preserves multiple submitted PDF identities independently.
- Existing catalogue earnings originate from delivered fulfilment items and `supply_price_paise * quantity`. The settlement builder inserts a stable order-scoped `earning` row and links it to a settlement. Phase 5 reads this association and reconciles against the agreed order snapshot. Acceptance of an invoice does not generate earnings, reservations, orders, payment entries, or a settlement.
- New invoices support INR and complete delivered item lines only. Submission rejects ineligible items, mismatched quantities, inconsistent paise arithmetic and overlaps with active structured or legacy claims. The database rechecks current eligibility before approval. Tax, adjustments and stated amounts reflect the supplier PDF. Review can record discrepancy explanations without changing the agreed amount or margin.
- `vendor_invoice_identity` remains a separate vendor registration record. `business_invoice_issuances` and the existing storefront/Studio endpoints remain separate financial document systems. Claimed invoice totals and posted earnings may differ. The unmatched value on detail measures unreconciled claim value. The workspace does not infer paid or outstanding balances.
- Each successful submission or correction freezes the header, lines and original ID for that version. The original bucket blocks anonymous access, browser overwrite and browser deletion. An eligible actor must register an uploaded object before it can appear on a version. A failed registration can leave an unlinked private object. It cannot create a submitted invoice or financial posting. Real Storage retention and archival procedures remain staging and operations dependencies.
- The new locator accepts invoice and version IDs, and the signed URL is created with the authorized user session. The old Edge Function takes a vendor order ID. It exposes the current legacy slot. Legacy archive rows with uncertain item and amount provenance remain outside structured totals.
- Approved invoices retain their active allocation. Phase 5 can flag a post-approval problem and notify the supplier without superseding the approved document. Actual credits, reversals, revised financial allocations and payments require the finance handoff documented in the contract.

## Verification

| Check | Result |
| --- | --- |
| Build and lint | `npm run build`, `npm run lint` and `git diff --check` passed. Vite emitted a bundle-size advisory. |
| Unit | **28 tests passed** across ten files, including new paise precision and display tests. |
| Browser | **29 Chromium fixture tests passed** in the final run. Three Phase 5 scenarios exercised Admin recording, rejection of inconsistent totals, correction, discrepancy approval, historical preview/download, printable summary and legacy navigation. The other 26 cases covered Phase 1–4 and catalogue regressions. Auth and Storage responses used browser fixtures. |
| SQL lifecycle | **25 assertions passed** in disposable PostgreSQL with a modeled Seller baseline. Verified Admin and Seller submissions, full-line and multi-order allocation, duplicate checks, same-tenant original access, immutable historical versions, AAL2, notifications, exact paise, protected reads and read-only settlement matching. |
| SQL race | **2 assertions passed** in a separate disposable database. A second Admin decision waited for the first transaction and then failed on stale revision. One decision and one Vendor notice committed. |
| SQL regressions | **116 assertions passed** across catalogue vendor operations (45), catalogue/source (11), commercial quotes (9), category expansion (27), datasets (7), category verification (7), and Admin verification (10). |
| Legacy signer handler | **6 fixtures passed** using Node’s test runner with a `Deno.test` adapter for the existing TypeScript handler suite. Hosted legacy deployment and actual private object access are separate checks. |
| Local URL | The updated [Vendor Invoices workspace](http://192.168.29.192:5173/admin/vendors/vendor-invoices) returned HTTP 200 on the LAN. Its structured data requires migration 053 on the selected backend and an authorized Admin session. |

Run the rollback-only SQL fixture with `psql -X -v ON_ERROR_STOP=1 -f supabase/tests/supplier_invoices.test.sql`. Run the same fixture with `-v invoice_race=1` only on a dedicated disposable Unix-socket database because that branch commits fixtures for the two connections. For isolated hosted acceptance, apply the shared migration stack, verify Auth and private bucket policies with the actual apps, and serve the legacy function against the isolated project. For a full local Supabase environment with the canonical Seller schema, use `supabase functions serve vendor-catalog-invoice --no-verify-jwt` and authorized fixture users. The function authenticates bearer tokens itself.

## Linked release gates and Windows handoff

The linked check used catalog and deployment metadata only. The migration ledger matched through 047 and lacked 048–052. The legacy recorder and service-only resolver, and Phase 4’s category request table, were present. The structured invoice table and private invoice bucket were absent. The linked `return-attachments` bucket is private and has a 15 MiB limit with PDF among the approved MIME types. Dedicated vendor product media remains unset. The Edge Function inventory listed `create-order` and `generate-invoice`. The legacy `vendor-catalog-invoice` function was absent from that inventory.

Reconcile recorded history against actual definitions through 052 on a canonical isolated Seller baseline. Verify Phase 4 and apply 053 there, run actual private verification and invoice Storage acceptance, and verify the legacy function on staging. Validate the shared Seller flow before release. Linked project reads made no database or Storage writes. No migration history repair, production deployment or Windows Seller code change was made.

The cross-portal gap matrix and Phase 4 Seller implementation report were absent from this checkout. The audit used the Admin functional audit, action matrix, shared backend contract, Phase 4 Admin contract/report, existing integration guidance, source migrations, initial schema inventory and current linked catalog metadata.

Windows Seller must regenerate API types from shared staging and add `/invoices` and `/invoices/:id`, preserving the legacy download action keyed by the order UUID. The new pages need eligible complete-line selection, paise entry, separate original upload and registration, idempotent save/submit, corrections and resubmission, historical version downloads, authorization and read-only settlement association. Resolve Vendor inbox links through the scoped invoice UUID APIs and complete the two-tenant staging checklist. See the [Phase 5 Vendor contract](FACTORY1800_PHASE5_VENDOR_CONTRACT.md).

# Factory1800 Phase 8C-2A dashboard implementation

The Admin Vendor Overview now separates current queues and all-cycle settlement balances from period activity. The previous overview labelled vendor order item supply value as “Vendor sales,” mixed stocks with period flows, displayed legacy settlement counts beside the Phase 6 workspace, and sent text-search parameters to dataset and settlement status filters. The dashboard and its compact Admin home panel now use migration 058. The existing Vendor Reports route shares the corrected projection. No new report exports or financial rules were introduced.

## Current operational metrics

All counts below describe the snapshot at `as_of`. Activity dates do not filter them.

| Display label | Source, record identity and current status | Destination |
| --- | --- | --- |
| Total, approved and suspended vendors | One `vendors.id` per account. Total includes every status. Named cards use exactly `approved` or `suspended`. Breakdown includes all existing statuses. | Vendor directory with matching optional `status`. |
| Pending verification, approvals under review and Vendor approvals | `vendors.id` with onboarding completed and `pending_verification` or `under_review`, matching the approval queue. Combined count includes both. | `/admin/vendors/approvals`, with optional exact `status`. |
| Category requests awaiting review | `vendor_category_requests.id`, visible to Admin through the Phase 4 list, in `submitted` or `resubmitted`. | `/admin/vendors/categories?status=pending`. |
| Submitted datasets, datasets under review, dataset review queue | `vendor_products.id` in `submitted`, `under_review`, or the union. Drafts, corrections and final decisions are excluded. | `/admin/vendors/products?status=submitted`, `status=under_review`, `status=pending_review`. |
| Active assignments, awaiting stock confirmation, price proposals, unavailable variants | `catalog_vendor_assignments.id`, active when `ended_at` is null. Pending has null `confirmed_at`, proposal has non-null `proposed_price_paise`. Unavailable counts active `product_variants.id` on confirmed active assignments where inventory on hand minus reserved is at most zero. No inventory means zero availability. | Active assignments open `/admin/vendors/assignments?assignment=assigned`. The subcounts do not link to an invented filter. |
| Awaiting acceptance, preparing fulfilments, ready for pickup | Catalogue-linked `vendor_orders.id` in `new`, `accepted/processing/packed`, or `ready_to_ship`, respectively. | Vendor Orders workspace. |
| Awaiting Admin or Vendor quote response | `commercial_quotes.id` from the authorized Admin list, in the corresponding effective `awaiting_*_response` state. Expired offers are excluded. | `/admin/vendors/quotations?tab=awaiting_admin_response` or `tab=awaiting_vendor_response`. |
| Released production work | One `customisation_production_orders.id` with `released_at` and `confirmed/in_production`. Excludes cancelled and completed production. | Custom Studio production workspace. |
| Pickups scheduled, collected awaiting inspection, parcels dispatched or in transit | One Factory1800 catalogue `vendor_shipments.id` per parcel. Scheduled requires a booking, no handover and ready work. Collected requires handover, no result and ready work. Transit uses `dispatched/in_transit`. | Shipping workspace. |
| Active vendor return cases | `vendor_return_cases.id` in `requested,vendor_review,approved,picked_up,received,inspected,refund_pending`. Excludes rejected and closed. | Returns workspace. It currently has no exact status filter, so the count has a separately labelled workspace link. |
| Invoices awaiting verification | `supplier_invoices.id` visible to Admin, in `submitted/resubmitted/under_review`. | `/admin/vendors/vendor-invoices?status=awaiting`. |
| Open support tickets | `vendor_support_tickets.id` from the authorized Phase 7 summary in the exact `open` state. In-progress, awaiting Vendor, resolved and closed are excluded. | `/admin/vendors/support?status=open`. |
| Pending and disputed settlement counts | One `vendor_settlements.id` in Phase 6 Admin-visible catalogue INR scope, with an attached canonical earning and the exact current state. | `/admin/vendors/settlements?status=pending` and `status=disputed`. |

## Financial position across all settlement cycles

Exact values are decimal strings of integer INR paise. Phase 6’s list summary calculates all authorized rows before pagination. The dashboard uses its definitions directly. The additional statement payable total uses the same catalogue and access scope.

| Display label | Source and included states | Destination |
| --- | --- | --- |
| Eligible unposted earnings | `catalog_settlement_deliveries` via the Phase 6 summary, with existing delivery, verified customer payment, completed day, return/window and no duplicate earning requirements. | Create Settlement eligibility workspace. |
| Net payable across statements | Sum of Phase 6 scoped INR `vendor_settlements.payable_amount` across all states. | Payments & Settlements workspace. |
| Awaiting payment, processing payments, disputed balance | Net payable for pending and failed; processing; and disputed statements, respectively. Disputed is a subset of outstanding. | Exact processing and disputed filters. Awaiting has no combined filter. |
| Outstanding balance | Pending, failed, processing and disputed statement payable. Excludes unposted earnings and completed statements. | Payments & Settlements workspace. |
| Recorded deductions | Phase 6 statement `deductions_amount` across the same statements. | Payments & Settlements workspace. |
| Confirmed external payments | Sum of explicit `confirmed_payment_paise`. If only unknown historical confirmations exist, show unavailable. | Payments & Settlements workspace. |
| Historical confirmations without an exact amount | Count of completed statements with null `confirmed_payment_paise`. | Payments & Settlements workspace. |

## Period activity

The default range is the last 30 IST calendar dates. The contract accepts up to 366 dates, inclusive. Timestamp comparisons start at Kolkata midnight and end just before midnight after the last date. The registration chart shows the latest 14 populated days within the range. The status chart shows all current vendor states. Period cards reflect events or explicitly state when a current status qualifies a period record.

| Display label | Exact source, identity and date basis | Destination |
| --- | --- | --- |
| New vendor registrations | `vendors.id` by `created_at`, all states. | Directory with `from` and `to` registration dates. |
| Fulfilments created | Catalogue-linked `vendor_orders.id` by `created_at`, all states. | Orders workspace has no matching creation-period filter. |
| Deliveries completed | Catalogue-linked `vendor_orders.id` by `delivered_at` when recorded, including work later returned. | Orders workspace. |
| Return cases opened | `vendor_return_cases.id` by `created_at`, regardless of later status. | Returns workspace. |
| Gross storefront receipts | One INR `payments.id` by payment row `created_at`, with current `paid/partially_refunded/refunded`. Excludes authorizations, pending and failed payments. Gross preserves captured amounts before refunds and includes internal storefront orders. Studio’s separate payment records are excluded. This is a recorded-payment date, including historical cases where provider capture time differs. | Admin Payments workspace. |
| Historical supplier line value | Catalogue `vendor_order_items.id`, historical `supply_price_paise × quantity`, work `created_at`. Excludes currently cancelled, rejected or returned work and lines. Missing snapshots make the amount unavailable. | Orders workspace. |
| Recorded vendor earnings | Canonical order-scoped INR `vendor_transactions.id` with type `earning`, source `catalog:<work uuid>` and Phase 6 settlement association, by `occurred_at`. For Phase 6 this is the ledger’s delivery date. | Vendor transactions/settlement lines. |
| Authorized ledger adjustments | Signed INR `vendor_transactions.id` in the same scoped settlements, with `catalog:adjustment:` source and return, refund or tax type, by `occurred_at`. | Settlement statements. |
| Approved supplier invoice claims | Exactly the approved `supplier_invoices.id` version, summed by the version’s `invoice_date`. | Structured invoices. |
| Vendor payments recorded and exact payment confirmations | Completed scoped `vendor_settlements.id` by `bank_confirmed_at` (recording timestamp). Money sums only exact `confirmed_payment_paise`; unknown-only periods return null. Exact count ignores unknown payments. | Payments & Settlements. |

The figures are independent views. Invoice totals do not create earnings, and recording a payment does not create a second earning. The dashboard does not compute contribution from those totals. It links to the existing Reports contribution view backed by `admin_catalog_contribution(period_start,period_end,cost_basis)`. Marketplace commission rules are unchanged.

## Activity and permissions

The recent activity table shows up to 20 events from the selected period. It projects a source kind, stable source event key, action token, validated UUID and timestamp. Sources include dataset history, assignment audits and Admin notices, commercial/category/invoice events, order exceptions, settlement/audit events, Vendor account changes and support. Internal notes, bank references, attachment locations and customer information are omitted. Assignment events use the product UUID to open its assignment editor, and other events open their exact detail records. Private drafts and records outside the independent review scope are filtered where their operational contracts require it.

## Changed files and database contract

- [Migration 058](supabase/migrations/202612180058_vendor_dashboard_summary.sql) adds `admin_vendor_dashboard(start_day date,end_day date)` for AAL2 Admin and `vendor_dashboard_summary(target uuid,start_day date,end_day date)` for approved members of their own Vendor. It preserves the older overview RPC for compatibility and extends the named dataset status filter without changing its signature. It reuses the Phase 3/4/5/6/7 summaries and leaves grants and RLS cutover rules from 056/057 intact.
- [Vendor Overview](src/pages/admin/vendors/VendorOverview.tsx), [Admin service](src/services/vendorAdmin.ts), [database types](src/types/database.types.ts) and [Admin CSS](src/styles/admin.css) implement the revised dashboard. [Dataset workspace](src/pages/admin/vendors/VendorDatasets.tsx) exposes the combined status. [Assigned products](src/pages/admin/AdminProducts.tsx) reads the supported assignment filter and preserves it when leaving a focused editor.
- [Browser fixture suite](e2e/vendor-dashboard.spec.ts) and [SQL regression suite](supabase/tests/vendor_dashboard.test.sql) cover the route, values and authorization. [Vendor contract](FACTORY1800_PHASE8C_DASHBOARD_VENDOR_CONTRACT.md) and [integration guide](VENDOR_INTEGRATION.md) record the Seller handoff.

## Verification and staging

- Production build, lint, 32 Vitest tests, and `git diff --check` passed. The Vite bundle-size advisory remains.
- 30 Chromium fixture tests passed, including six dedicated dashboard cases with actual rendered fixture rows, destination RPC filters, mobile layout, periods and exact money.
- Twelve disposable SQL suites passed, including the dedicated 058 suite and neighbouring security, RLS, dataset, assignment, quotation, category, order, invoice, settlement, support and Studio regressions. SQL exercised the actual list functions and the new summary on synthetic data, including ownership and field denials, 133 current fulfilments in one Vendor, midnight boundaries, and a monetary sum above the JavaScript integer range.
- The disposable database was cloned from the version-ordered 001–057 replay with a synthetic Supabase and Seller baseline. Merchant data coverage, real Auth/roles and Windows integration need shared staging verification. Migrations 048–055 still require their existing ledger reconciliation. Keep 057 on its coordinated rollout plan. Stage 058 and both clients in an isolated environment first.
- The Admin route was reachable at [192.168.1.38:5173](http://192.168.1.38:5173/admin/vendors/dashboard). The dashboard’s new API was exercised against fixtures and disposable SQL. The linked hosted project still needs 058 before the updated UI can show live metrics.

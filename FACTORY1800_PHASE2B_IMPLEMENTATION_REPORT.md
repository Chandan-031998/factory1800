# Factory1800 Phase 2B implementation report

Phase 2B extends **Admin → Customer Orders** with a manual fulfilment workflow for approved platform-stock purchases. The pilot starts disabled and needs an approved product list, active shipping methods and verified delivery PINs before use. Issued orders keep their workflow when the pilot setting changes.

## Implemented workflows

| Area | Behaviour |
| --- | --- |
| Checkout and ownership | Reuses the Phase 2A cart quote, checkout intent, order, order lines and stock reservation. During the pilot, every line must be an approved platform product and the delivery method, PIN and COD combination must be serviceable. Completed checkout retries retain the original order. Eligible orders create zero vendor child orders. |
| Admin Orders | Displays the customer, address, order amount, payment, ownership, SKU, variants, quantities, reservations, fulfilment milestones, shipment history and audit details. The existing order list filters both pilot milestones and historical statuses. Older orders have an evidence reconciliation note action with no operational side effects. |
| Preparation and inspection | Warehouse staff verify SKU, record quantities and discrepancies, and complete line-level checks for product, variant, quantity, condition, damage, colour, applicable size and packaging readiness. Failed inspection prevents packing and handover. Reinspection preserves earlier results. |
| Parcels and delivery | Multiple packages record measured dimensions and weight, packing actor, quantities and notes. Staff record courier tracking, pickup location, actual handover or exception evidence and delivery updates. Staff can correct tracking or void a package for repacking before the relevant handover boundary. |
| Stock and cancellation | Handover commits only the package’s units. The order remains packed until every active unit ships. Full cancellation releases all remaining reservations once. Before packing, partial COD cancellation releases only the selected quantity and retains the original checkout snapshot. |
| Customer account | Account shows safe fulfilment progress and links to the order-number tracker. Tracking shows each parcel, its contents, valid courier link and staff-recorded status. Important updates enter the existing notification feed. |
| Shipping and COD | Admin Settings edits the canonical rates and free-shipping thresholds in `shipping_methods`, global COD eligibility and per-method PIN rules. Finance can record verified collection or a missing, short or disputed collection. Delivery leaves COD pending until finance records a matched full receipt. |
| Returns and finance | Customers select delivered items and quantities and can attach private evidence. Support reviews requests, Admin manages pickup and finance, and warehouse staff receive and inspect the goods. Saleable goods return to stock once. Confirmed external refunds use the Phase 2A ledger with item and collected-payment caps. |
| Reporting and invoicing | Reporting uses the retained quantities and discounts while preserving the originally booked total. Pilot invoices use the final active line snapshot after all active units ship. Existing issued PDFs are reused. |

## Changed source

- Operations and shipping forms are in [AdminOrders](src/pages/admin/AdminOrders.tsx), [CoreFulfilmentPanel](src/pages/admin/CoreFulfilmentPanel.tsx), [AdminSettings](src/pages/admin/AdminSettings.tsx), and [CoreShippingSettings](src/pages/admin/CoreShippingSettings.tsx). Return disposition extends [CatalogReturnDetail](src/pages/admin/vendors/CatalogReturnDetail.tsx). Scoped returns access is in [adminAccess](src/lib/adminAccess.ts).
- Storefront connections are in [Checkout](src/pages/Checkout.tsx), [Account](src/pages/Account.tsx), [TrackOrder](src/pages/TrackOrder.tsx) and the [order service](src/services/orders.ts). RPC and projection types live in the [fulfilment service](src/services/coreFulfilment.ts) and [database types](src/types/database.types.ts).
- Catalogue document rendering uses the [generate-invoice edge function](supabase/functions/generate-invoice/index.ts). The [admin data service](src/services/adminData.ts) and [Reports export](src/pages/admin/AdminReports.tsx) carry the partial cancellation metric.
- Database migrations 072–076 and the independent test suites are detailed in the [database manifest](FACTORY1800_PHASE2B_DATABASE_CHANGE_MANIFEST.md) and [acceptance report](FACTORY1800_PHASE2B_ACCEPTANCE_REPORT.md).

## Operating limits

- Pilot exchanges and replacement orders are gated. The current order and payment contracts lack a linked, idempotent replacement reservation and dispatch path. Use a return case and a confirmed external refund when eligible.
- Partial cancellation is available on unpacked, unpaid COD orders. Staff can void unshipped packages for correction before any handover. A shipped unit follows an exception or return workflow. Shipping charges remain at the accepted rate during a partial cancellation.
- A return line has one disposition per case for its selected quantity. Damaged, quarantined and ineligible goods create no available stock. A separate warehouse quarantine inventory or multi-disposition split within one line is outside this implementation.
- Returned-to-origin records the carrier exception. It creates no stock or payment movement. When delivery cannot finish because a parcel returned to origin, the warehouse must reconcile it before any future stock or money action.
- One confirmed refund ledger entry is allowed per return case. Different eligible cases can produce separate partial refunds up to the actual collected balance. Shipping is eligible only when one case includes the entire active delivery.
- Real Supabase staging acceptance is **NOT VERIFIED**. Gateway discovery, MFA, production-equivalent document generation and courier operations still require an authorized isolated environment.

Historical vendor and mixed orders retain their original workflow. Custom Studio continues to use its own order, finance and tracking contracts. The change is local and the production pilot remains inactive.

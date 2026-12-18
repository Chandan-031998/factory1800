# Factory1800 Phase 8A remaining work

18 December 2026 · Priorities describe release sequencing. Owners refer to Admin/storefront, Vendor Seller Central, shared backend or business management. [Audit](FACTORY1800_PHASE8_ADMIN_AUDIT.md) · [Backend evidence](FACTORY1800_PHASE8_BACKEND_READINESS.md) · [Action matrix](FACTORY1800_PHASE8_ADMIN_ACTION_MATRIX.md)

## P0 · Security, integrity and release blockers

| Task | Owner | Dependency and acceptance |
| --- | --- | --- |
| Reconcile migration history 048–055 in shared staging | Shared backend | Inventory complete DDL, functions, indexes, triggers, grants, policy predicates and Storage from a canonical replay and the linked schema. Document why the ledger differs and get the reconciliation procedure approved before any hosted change. Confirm both clients use the accepted database version. |
| Provision private product originals and verify private evidence | Shared backend, Vendor, Admin | Select the correct separate product bucket and test original and history byte equivalence, supported media, private cross-tenant denial, verification evidence, invoice originals, settlement proof and support attachment flows. |
| Deploy or verify required function artifacts | Shared backend, Admin/storefront | Vendor legacy invoice and support signer are absent. Verify the five local Studio functions required by the enabled workflows and compare the two deployed checkout/customer invoice artifacts to intended contracts. Use staging Auth and provider test mode. Validate signature and object authorization before opening general access. |
| Restrict sensitive browser projections and legacy policy exposure | Shared backend, Vendor, Admin | Scope buyer name/contact/address by operational need and appropriate fulfilment state. Review raw and encrypted bank fields, verification references and browser write grants. Prove two-tenant denial, AAL1 Admin denial and approved-only access through direct tables, RPC and Storage while preserving eligible non-approved support and onboarding. |
| Prove settlement and invoice integrity with reconciled staged data | Shared backend, Admin, business management | Trace an agreed historical price through delivery, eligible earning, invoice allocation, adjustment, full external payment and remaining balance. Reconcile an unpaid, COD-paid, returned and disputed scenario. Use repeat commands and two reviewers to confirm one financial event and notification. Confirm which independent approval steps the business requires. |
| Restore current role-based regression coverage | Shared backend | Update the stale general RLS fixture in a separately authorized implementation task and make the canonical disposable replay use the current policy and role schema. Exercise approved, pending, rejected, suspended, foreign and eligible support personas before accepting release. |
| Validate curated publication and first real cross-portal checkout | Admin/storefront, Vendor, shared backend | Require an explicitly published Admin product and live active assignment, test supported checkout payment state and correct scoped fulfilment group, preserve seller and retail price snapshots and prove one customer receipt. Gate any enabled online catalogue payment on the approved payment implementation and retry checks. |

## P1 · Incomplete core workflows

| Task | Owner | Dependency and acceptance |
| --- | --- | --- |
| Correct dashboard quick links and KPI definitions | Admin, shared backend | Product cards open the intended dataset review states and settlement cards open the intended catalogue queue. Show as-of inventory separately from dated flow counts. Distinguish retail receipts, gross supply value, eligible earnings, adjustments, reconciled vendor payments and remaining balance. Match representative IDs and totals to source records. |
| Complete vendor returns/shipping navigation and legacy routing | Admin, Vendor, shared backend | Add or connect actionable case/order history and reverse logistics destinations. Ensure resolved returns and authorized adjustments keep exact cross-record identity. Give legacy quote notices their actual list or adapter. Link quick supply review notices to the correct target. |
| Reconcile Custom Requests with Studio operating model | Admin, Vendor, business management | Decide migration/retention of legacy request rows and how users reach the active Studio queue. Run configured and negotiated offers from initial request through design, verified payment, production, QA and fulfilment. Check manufacturer-only scope and quantity one for published categories. |
| Run the full order/quantity and fulfilment matrix | Admin/storefront, Vendor, shared backend | Test one through four distinct products, same-vendor and split-vendor carts, mixed internal/vendor carts and repeated quantities. Include acceptance, prep delays, pickup, inspection, separate/consolidated delivery, stock unavailable, partial cancellation and reallocation. Verify customer and Seller notices and historical amounts for every case. |
| Verify both Seller inboxes and actual link receivers | Vendor, Admin, shared backend | Obtain/access the Windows Seller working tree and compare deployed routes to the contracts. Traverse both application inboxes by UUID for datasets, assignments, quotes, onboarding, documents, categories, orders, returns, invoices, settlements, support and Studio. Test retry deduplication, deleted/denied targets, and legacy links. |
| Document and enforce editable account data | Vendor, Admin, shared backend | Publish authoritative role/field mapping for business details, document replacement, pickup data, banking, staff access and notification preferences. Verify review reset where required and preference effects. Keep workflow evidence linked across both portals. |
| Exercise assignment, category and invoice revision boundaries | Vendor, Admin, shared backend | Verify source/draft curation and permission after exact grant, supplier confirmation and stale reservations, rejected invoice allocation release and approved-version immutability. Confirm post-approval corrections and disputes are linked to the original event. |
| Complete support attachment and related record acceptance | Vendor, Admin, shared backend | After signer deployment, exercise ticket origin, notices, attachments, pagination, resolved/closed/reopen and unread for both parties. Test rejected and suspended account usage with actual identities, cross-tenant denial and each related record type. |

## P2 · Usability and reporting

| Task | Owner | Dependency and acceptance |
| --- | --- | --- |
| Design reconciled Vendor reports and exports | Admin, Vendor, shared backend | After KPI definitions are approved, provide role-scoped order, product, returns, invoices, earnings and settlement filters, with report currency/date definition, stable CSV records and totals reconcilable to authoritative statements. |
| Improve review history and compatibility navigation | Admin, Vendor | Verify back/filter state, keyboard and mobile actions, pending operation status, legacy route destinations, and long histories/pagination using realistic records. Preserve exact product and version identities. |
| Record retention and coverage for historical workflows | Shared backend, Admin, Vendor | Document originals, agreements, proofs, old support adapters and settlement statements. Specify lifecycle and validated read-back before any expiry or archival job is enabled. |

## Business decisions

| Decision | Owner | Outcome needed |
| --- | --- | --- |
| Supplier invoice issuance authority | Business management, Admin, Vendor | Decide whether Factory1800 may issue self-billed invoices or only record supplier-issued originals, who controls numbering/tax details and how amended and post-approval documents are handled. |
| Commission provenance and fees | Business management, shared backend | Confirm the agreed-price catalogue model, identify any historical commission entries, approve attribution and labels and define how approved deductions are distinguished from commissions. |
| Vendor promotions | Business management, Admin | Decide whether Vendors may propose campaigns within Factory1800’s control of pricing and marketing. Define permitted submission, review, activation, expiry and storefront effects before implementation. |
| Vendor payout and adjustment policy | Business management, shared backend | Decide partial payouts, reversals, failed payment corrections, net-zero/negative balances, maker/checker requirements, authorization for deductions and external-payment ownership. The current verified flow records full external payment. |
| Catalogue payment and logistics scope | Business management, Admin/storefront | Confirm supported online payment/COD policy, carrier integration, proof retention, prepared-stock exception SLAs and which buyer fields a supplier needs at each stage. |
| Customization quantity and group options | Business management, Admin/storefront | Confirm quantity one for normal published configurations and explicitly approve any optional group offering or higher minimum. Maintain distinction between Studio requests and supplier quotations for catalogue pricing. |

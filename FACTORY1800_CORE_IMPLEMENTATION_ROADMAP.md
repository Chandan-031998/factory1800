# Factory1800 core implementation roadmap

**Phase 1 planning deliverable · 21 December 2026**

This is a proposed implementation sequence. The current audit authorizes documentation only and ends at Phase 1. [Audit findings](FACTORY1800_CORE_SYSTEM_AUDIT.md) · [Data and operation matrix](FACTORY1800_ADMIN_CUSTOMER_CONNECTION_MATRIX.md)

## Release sequence

| Phase | Priority | Deliverable | Dependencies and exit criteria |
| --- | --- | --- | --- |
| 2A · Staging baseline and hardening | P0 | Establish a controlled schema/runtime baseline. Resolve checkout snapshot, idempotency, coupon locking, authorized access, COD receipt and report invariants (C02/C03/C04/C09). | Authorized redacted schema inventory, synthetic staging users, safe provider flags, reviewed migrations and customer/account negative tests. No production rollout through this gate. |
| 2B · Admin-managed COD fulfilment | P0 | Deliver platform-stock preparation, QC, packaging, manual parcel creation, dispatch, delivery, cancellation, receipt, return and financial controls (C03/C05/C08/C13/C14). | 2A invariants, owned stock and verified pincode/carrier operating rules, role matrix, inventory/accounting sign-off and separate parcel/payment state. Demonstrate clean order lifecycle without vendor involvement. |
| 2C · Admin/storefront and account corrections | P1 | Fix parent listing, page publication/homepage sections, shipping settings, catalogue publication recovery, address/defaults, relevant pagination and account detail (C06–C12). | Canonical data contracts, policy-aware cache refresh, actor-scoped database tests. A separate public/customer session must observe intended changes. |
| 3 · Cashfree sandbox | P0 for online release | Trusted payment order/session, checkout, event verification, retries, hold expiry, refunds and reconciliation. | 2A–2C release acceptance; Cashfree sandbox access, supported API version, approved webhook/return configuration. Prove zero duplicate financial/fulfilment changes before considering production activation separately. |
| 4 · Shiprocket staging | P0 for automated shipping | Auth, pickup locations/serviceability/rates, parcel/AWB, documents, pickup, tracking, cancellation, NDR/RTO, reverse and COD remittance. | 2B parcel/event contracts, approved provider test account or fixture sandbox, authenticated tracking and synthetic shipping addresses. Prove safe manual fallback and verified provider retry behavior. |
| 5 · Vendor activation decision | Separate approval | Enable the existing vendor-compatible path only after core controls and platform flows pass. | Redacted assignment inventory, eligible/ineligible/mixed test cases, tenant isolation, side-effect reconciliation and an explicit cutover plan. Vendor Portal and vendor settlement implementation are outside this roadmap's core changes. |

## 2A · Baseline and money/stock gates

1. **Establish the authorized staging baseline.** Record migration versions, schema hashes, key constraints, effective role grants, definer functions, triggers, storage bucket policy and gateway flags. Verify which project is isolated before allowing writes. Use synthetic actors for anonymous/public, buyer A and B, catalogue staff, warehouse/orders staff, support, finance/admin with AAL1/AAL2, vendor A and B and service-only workers. Compare applied SQL and frontend clients against the repository chain before adding migrations. [Migrations](supabase/migrations) · [Local integration tests](supabase/tests)
2. **Single checkout snapshot.** Freeze purchasable lines and unit prices under one transaction or immutable quote contract. Validate inventory and active variants, authorization/ownership, PIN/address, quote staleness, discounts, tax, method and declared currency. Derive order totals and line allocation from the same inputs. Lock coupon quota and verify redemption constraints under concurrency. Scope replay keys to actor and intent fingerprint, return the original order for a matching retry, and reject conflicting reuse. [Current transaction](supabase/migrations/202612160040_catalog_vendor_fulfilment.sql:160)
3. **Stock movements.** Keep the inventory ledger and exact-once reserve, release, commit and disposition rules. Require movement evidence before changing counters. Reconcile by variant and order line and surface mismatches to authorized operators. Preserve supplier stock protections and do not release previous-supplier inventory as current availability. [Stock trigger](supabase/migrations/202612160039_catalog_vendor_assignments.sql:280) · [Order exceptions](supabase/migrations/202612160042_catalog_order_exceptions.sql)
4. **Financial truth and security.** Use receipt/refund ledger and explicit business periods for sales and net reports. Remove generic refund transition authority unless a completed refund record already supports it. Retain idempotent manual COD acknowledgement, separate proof from delivery, enforce minimum server-side permissions and MFA for sensitive actions, and record actor/reason/reference in narrow audit trails. [Dashboard](supabase/migrations/202612060020_admin_customer_roles.sql:95) · [Refund guard](supabase/migrations/202612160043_catalog_returns.sql:163)

### Acceptance for 2A

| Test | Required result |
| --- | --- |
| Two buyers compete for last unit; staff changes price while a checkout finalizes | At most one hold for last unit; no negative stock or mismatched order header/lines; explicit stale-price resolution. |
| Different eligible carts compete for last coupon use | Exactly the configured number of committed uses; rollback loses no quota; cancellation policy restores or preserves usage as documented. |
| Retry same intent after a committed but lost response, then replay changed address/cart/method | Same intent returns same order and one set of stock/payment/notice effects; changed intent gets a controlled conflict. |
| Guest, owner, another buyer, scoped staff and elevated admin | Owner gets only their own rows, QC staff lacks refund authority, unprivileged staff cannot acknowledge COD or pass financial policy gates, tenant separation remains enforced. Verify Storage and expiring documents as well as RPCs. |
| Paid, pending, partially refunded and fully refunded periods; cancelled item | Reports reconcile to exact expected gross, receipts, refunds and net balances without double subtraction. Cancelled lines are excluded where defined. |

## 2B · Compatible temporary Admin fulfilment

### Routing decision

| Inventory ownership at checkout | Proposed behavior |
| --- | --- |
| Platform-owned stock with no active supplier assignment | Use existing core checkout/order/items and platform stock. Create staff work in the Admin fulfilment queue. No synthetic vendor, vendor payable or vendor notification. |
| Active confirmed and eligible vendor assignment | Preserve the existing allocation contract and child records. Until that path is approved operationally, gate pilot assortment to platform stock and leave already allocated orders in their existing authorized workflows. |
| Active assignment is unconfirmed/ineligible | Return unavailable with an internal reason for authorized support. Do not erase the assignment or implicitly reclassify its stock as platform-owned. |
| Mixed platform and eligible vendor lines | Retain one commercial order and attribute parcel, reservation, return and cancellation to lines. During pilot, gate mixed dispatch or mixed checkout availability explicitly until per-line parcel/exception tests pass. |
| Custom Studio production | Keep Studio quote, design, payment, production and supplier gates separate. Continue independently verified flows. Do not substitute platform COD for Studio finance or bypass its manufacturing release rules. |

The current routing predicate and allocation already distinguish absent and invalid assignments. Confirm live stock ownership using authorized redacted counts before enabling any collection. Record planned routing at order-line acceptance through an additive design reviewed in Phase 2, so a later assignment change does not silently redirect historical responsibility. Reuse existing orders, line and inventory ledgers, customer tracking routes and vendor links. Consolidate projections, not historical business records. [Routing SQL](supabase/migrations/202612160039_catalog_vendor_assignments.sql:34) · [Allocations](supabase/migrations/202612160040_catalog_vendor_fulfilment.sql:26) · [Legacy shipment contract](supabase/migrations/202612060015_fulfilment_returns.sql:21)

### Staff fulfilment, payment and shipment states

| Domain | Proposed transitions and authoritative action |
| --- | --- |
| Commercial order | Confirmed (eligible COD or verified prepaid) → processing → packed/ready → dispatched → delivered. Cancellation is permitted under prior physical/payment conditions. Return request/receipt outcomes are visible as linked events. Display order refund outcome from qualified payment/refund state. |
| Physical parcel | Allocate → pick → inspect (pass/fail with reason, SKU, quantity and packaging checks) → pack (size, weight, contents) → create tracking parcel → verified handover → in transit/out for delivery → delivered or carrier exception. A failed inspection blocks handover until corrected. Warehouse staff own packing/QC, authorized logistics staff own handover/carrier evidence. |
| Payment | COD pending until verified collection, then paid. Prepaid pending/attempted until provider capture, then paid. Refund requested/pending/partially refunded/refunded only with corresponding credit evidence. Finance role owns collection/proof/adjustment. Delivery alone does not change payment. |
| Reverse logistics | Eligible item/quantity → approved or rejected → scheduled/handed over → warehouse receipt and inspection → disposition (saleable/quarantine/damaged) → replacement or decision to refund. Record stock change at controlled disposition and preserve original order lines. |
| Audit and visibility | Record idempotent operation, timestamp, actor, reason, old/new state and provider/external reference. Keep personal data out of operational logs. Publish a customer-safe tracking timeline that can combine manual and vendor parcels and explain cancellation, returns, and delayed packages. |

Use one guarded server transition for a handover and matching inventory commit, with parcel and order status updated consistently and a customer notification recorded once. Existing staff and vendor MFA/role checks remain in force; use narrowly scoped service operations rather than general raw writes. Plan the reversible cutover: record versioned operations, maintain old read compatibility, allow the core pilot feature to be disabled without rewriting orders, and reconcile queued state after interruption. [Existing order/stock RPC](supabase/migrations/202612160042_catalog_order_exceptions.sql:89) · [Tracking projection](supabase/migrations/202612160040_catalog_vendor_fulfilment.sql:452)

### Acceptance for 2B

- Create an unassigned platform COD order without any vendor rows. Verify reservation, preparation, failed inspection, recovery, packing, manual tracking, handover, delivery, buyer tracking and authorized COD receipt. No vendor earnings, notifications or audit history are fabricated.
- Attempt dispatch without a parcel, QC or handover proof; reject safely and preserve stock. Replay dispatch, receipt and cancellation; stock and notifications move exactly once. Cancel before dispatch; verify coupon policy and reservation release. Reject cancellation after physical handover and offer a supported return path.
- Test manual shipment create/update, late carrier observation, malformed tracking link, two parcels and buyer ownership. Controlled UX explains terminal and exception states.
- Request full and partial returns, inspect mixed outcomes, quarantine damaged items, replace a line only from reserved stock and confirm refund record with legitimate reference and cap. Reconcile ledger, document and customer history.
- Verify active confirmed supplier and active ineligible supplier outcomes. Confirm existing allocated/mixed orders, actor isolation, links/history and consolidated tracking remain intact. Perform full routing tests in isolated staging only.

## 2C · Admin and storefront correctness

| Work package | Fix and dependency | Acceptance |
| --- | --- | --- |
| Category and availability C06 | Adjust canonical search/category semantics. Coordinate client filters, seed/static metadata and category rules. | Published child SKU displays on parent and child pages; hidden child rows stay hidden; archived and unavailable stock behave consistently. |
| Content and banners C07 | Atomic publish/unpublish with publication time, explicit route resolution, allowlisted section renderer, and targeted live/SEO refresh. | New generic page appears for another anonymous session; scheduled/expired banner visibility, FAQ and navigation change, and homepage order match permitted Admin writes. |
| Pricing, shipping and product writes C08/C10 | Reuse authoritative shipping methods, validate rate nonnegativity, make publication and asset staging recoverable, and unify copy/import validation. | Edit rate and observe exact checkout result including thresholds; verify price changes, same-SKU duplicates, rejected asset upload, safe retry and readable row-level import outcome. |
| Account, address, tracking C11/C14 | Add order item/detail routing, address edit/remove and atomic set-default, explicit terminal statuses and consistent HTTPS link policy. | Two buyer sessions see only own details, new default is unique, old quantity/price snapshot and invoice remain valid after catalogue edits, proper UI from 320 px to desktop. |
| Reports/roles C04/C09/C12 | Align delegated portal access to server claims, use server pagination and independently reproducible exports, harden sensitive filters and CSV fields. | Complete results beyond caps, stable page ordering, refund totals match audit ledger, export safe for spreadsheet viewing, and invalid roles denied at backend. |
| Studio independent gate | Confirm published revisions, quote/approval, locked costs, attachment scope, buyer workflow and production release for approved suppliers. | Mocked and staging synthetic cases pass; Studio's established payment provider and ownership checks remain unchanged while the core gateway is staged. |

## Phase 3 · Cashfree sandbox plan

- Create a provider adapter at the server boundary. Use the validated local order/hold amount, currency and idempotency key, return only the checkout session, and separate the provider order from attempts and internal order state. Keep COD as an independent choice. Model expiry, abandoned holds and late-capture review. [Cashfree order API](https://www.cashfree.com/docs/api-reference/payments/latest/orders/create-order)
- Verify authenticated webhook bodies before parsing or writing business state. Store safe event/attempt identifiers, verify currency and amount, and reconcile ambiguous cases with authenticated provider queries. Browser redirect is a status display only. Reuse the payment/event schema where compatible, preserving Studio Razorpay settlement logic. [Verification](https://www.cashfree.com/devstudio/preview/pg/tools/webhookVerification) · [Idempotency](https://www.cashfree.com/docs/payments/online/webhooks/webhook-idempotency)
- Add admin payment review and reconciliation for captures, partial refunds, fees and settlements. Refund to the original payment path with a stable refund reference, track asynchronous confirmation, keep cumulative refunds bounded and update customer documents after proof. [Cashfree refund](https://www.cashfree.com/docs/api-reference/payments/latest/refunds/create-refund)
- **Sandbox gate:** retry timeout and provider errors, duplicate/out-of-order signed events, rejected test signatures and wrong amounts, repeated user return, late success after expiry and partial/full refunds. Confirm one qualifying capture/fulfilment release, one accepted refund effect per operation, stable stock ledger and exact reconciliation. Provider keys, endpoints and flags must be environment-specific. Production activation needs separate approval.

## Phase 4 · Shiprocket staging plan

- Implement server authentication and token handling. Map approved pickup locations, capture parcel dimensions/weight and usage type, check pin and COD serviceability and select a courier with explicit rate/ETA handling. Keep a verified manual fallback and transparent charges. [Shiprocket API](https://apidocs.shiprocket.in/?version=latest)
- Bind provider order/shipment/AWB to local parcels. Persist intent before provider calls, recover after timeouts by stable reference, and generate secured label/manifest downloads and pickup requests with provider prerequisites. Record cancellation only after provider confirmation where required. [Shiprocket API](https://apidocs.shiprocket.in/?version=latest)
- Process authenticated tracking and exception events with deduplication, source-time/received-time, monotonic transitions and conflict reporting. Support NDR follow-up, RTO, reverse pickup and warehouse inspection. Reconcile COD remittance by parcel and receipt reference. [Shiprocket API](https://apidocs.shiprocket.in/?version=latest)
- **Controlled test gate:** unserviceable pin, unsupported COD, bad dimensions, two parcels, lost create/AWB response, duplicate/late tracking, disrupted pickup, cancellation, failed delivery/NDR, RTO, reverse pickup and short/duplicate COD remittance. No live shipment is required for the initial fixture gate. Confirm provider test facilities and account permissions before external staging tests.

## Vendor decision and cutover

Maintain separate capability gates for COD pilot, core prepaid, carrier automation and vendor allocation. Review actual assignment cohorts before enabling commerce for a product set. Require synthetic test coverage of platform-only, assigned, mixed, cancelled, returned and refunded orders. The buyer order number, historical line snapshot and customer tracking view must remain stable regardless of fulfilment ownership. Keep vendor settlement logic and seller repository outside the planned changes. [Vendor bridge](supabase/migrations/202612160040_catalog_vendor_fulfilment.sql) · [Cutover policies](supabase/migrations/202612180057_vendor_security_browser_cutover.sql)

**Recommended Phase 2 scope:** 2A core integrity and permissions, 2B admin COD pilot and 2C corrections to the Admin/customer connection. Provider engineering and vendor activation have separate gates. Stop at Phase 1 documentation for this request.

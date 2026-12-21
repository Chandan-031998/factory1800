# Factory1800 Phase 2B fulfilment contract

## Enrolment and authority

The pilot starts off. When enabled, checkout requires every product to be on the approved list and to have platform-owned stock. The requested shipping method must be active, the address PIN verified for that method, and COD allowed globally and for that PIN. The server verifies the accepted charge against `shipping_methods`. A checkout retry of an existing accepted intent returns the same order. Historical orders continue through the original fulfilment path, and vendor allocations cannot be added to an enrolled pilot order.

| Caller | Authority |
| --- | --- |
| Buyer | Read only their orders and safe parcel projections. Cancel an eligible order before any handover. Request eligible delivered quantities and upload private evidence. |
| Warehouse or Admin, AAL2 | Prepare, inspect, pack, correct and void eligible parcels, record physical handover and delivery, cancel active quantities before packing, receive returned goods and record disposition. |
| Support, AAL2 | Review returns and attached evidence. Warehouse or Admin records receipt and disposition. |
| Admin finance, AAL2 | Record verified COD evidence or a collection exception, arrange reverse pickup and confirm a refund made externally. |
| Settings permission or Admin, AAL2 | Edit shipping methods, PIN rules and pilot eligibility through the settings RPC. |
| Catalogue and reporting roles | Use their existing catalogue or reporting permissions. They cannot perform warehouse or finance operations. |

## Milestones and package relationships

1. An accepted COD order starts **Confirmed**. Staff start **Preparing** and verify line SKU and quantities. Missing or damaged quantities keep the line in preparation until corrected.
2. Completed picking leads to **Awaiting quality inspection**. A failed result or reinspection request records the reason and blocks packaging. A passed latest inspection for every active line enables **Ready to pack**. History preserves every recorded inspection.
3. Each package maps quantities to the existing order lines. The sum across active packages cannot exceed the active units. Each package has at most one shipment in the existing `shipments` table. All active quantities must be packed before physical handover. A voided parcel remains in staff history and releases its packing allocation.
4. Manual shipment progression starts at **Created**, then **Ready for handover** and **Handed over**. Staff can record **In transit**, **Out for delivery** and **Delivered**. An explicit **Delivery exception** can transition to transit, out for delivery, delivered or **Returned to origin**. The latter retains the exception evidence and has no automatic financial or inventory outcome.
5. A handover records the physical time and proof in the warehouse ledger and commits stock for that parcel. The parent becomes **Shipped** after the last active unit ships, and **Delivered** after the last active parcel is delivered. The buyer can see individual parcels move ahead of the parent.
6. Buyers see quantities, parcel status and carrier links in **Track Order**. Account shows a redacted aggregate milestone. Private notes, actor IDs, return evidence and COD references stay outside the tracking projection.

## Stock and audit

One order lock serializes fulfilment, cancellation and returns. Operation IDs bind explicit warehouse commands to the order, caller and payload. The same successful command returns its previous result. Package sales reference the parcel and variant and have unique ledger keys. Dispatch reduces both quantity on hand and reserved quantity. Cancellation releases reservations without selling stock. Partial cancellation preserves the original item record and recomputes the remaining order obligation from the original unit price and allocated discount and tax.

Return approval and receipt change case state. An authorized disposition decides whether saleable stock increases once. Quarantine, damaged and ineligible dispositions do not increase available stock. The event ledger records actor, timestamp, operation and private evidence. Historical reconciliation notes provide a way to retain evidence without asserting a package or inventory movement.

## COD, refunds and documents

Delivery leaves COD pending. Finance records actual amount, collection or review date, bank/courier reference and confirmation evidence. A matched full receipt creates one paid ledger row. Short, missing or disputed receipt records retain a pending balance. The return case must be completed and eligible before finance records an external refund. An item’s pro-rated retained payment amount and the original confirmed payment cap the refund. Cumulative returns cannot exceed the delivered active quantity. A full delivery returned in one case can include its original shipping charge. Each case can record one confirmed refund and replay it safely. Pilot replacement fulfilment has no order-writing entry point.

Pilot invoices are available after all active units ship and use the reconciled quantity and totals. Collected payments and confirmed refunds continue to drive finance reporting.

## Future boundaries

- **Shiprocket.** `shipments` remains the canonical shipment record. Provider reference, external order ID, AWB, courier ID and provider event history have reserved private storage linked to that shipment. A future adapter will need a verified provider ingestion contract and separate release authorization. Staff-recorded transitions never claim carrier verification.
- **Vendor integration.** Historical supplier responsibility, settlement logic and vendor tenancy stay on the legacy flow. A future mixed-fulfilment release needs explicit package ownership, allocation-ledger coordination and commit/return rules across both owners.

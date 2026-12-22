# Local delivery partner contract

## Configure delivery

1. In **Admin → Logistics & Shipments → Delivery Partners**, create an active partner with its service city and state, serviceable PINs, operational contact, type, expected days and charge. The office address and internal remarks are staff-only. Save another entry for a partner serving a different city.
2. In **Logistics & Shipments → Shipping Rates**, configure the active shipping method, its customer charge, free-shipping threshold, ETA and authorized delivery PINs. Ensure the eligible Cashfree assortment uses the existing platform-product approval rules. For the prepaid launch, leave **Allow Cash on Delivery at checkout** off.
3. Open Checkout with a synthetic buyer. Use the configured city, state and PIN together. Destination names are matched case-insensitively after trimming. A PIN must appear in the shipping method and in at least one active partner covering the destination. There is no India-wide default. Partner charges are an internal expense separate from the accepted shipping quote.

## Fulfil an order

1. Confirm the order shows a verified payment. Prepare, pick, inspect and pack using the existing Admin checklist.
2. On each packed parcel, choose an eligible local partner and save pickup location, optional partner reference, estimate and any notes. Factory1800 retains a unique internal reference. Use the **Customer-visible update** field for the message intended for the buyer.
3. Mark the parcel ready for handover, then record physical handover and its evidence. A supplied handover time must follow packing and be no later than the current time. Each replay uses the existing operation identity and yields one inventory movement. Other packages retain their own status and stock until handover.
4. After handover, record transit, out-for-delivery, delay, failure or delivery. Delivery requires staff evidence. A delayed or failed parcel can resume transit or return to the warehouse under the controlled transitions. Staff can inspect a returned parcel and record saleable, damaged, quarantined and missing quantities. The inventory transaction covers only inspected saleable stock.
5. Verify the buyer sees the package update in **Order details** or **Track Order**. Deactivating a partner stops new assignments and preserves existing shipment snapshots and tracking.

## Manage returns

Approve an eligible item return, choose an eligible delivered partner for manual reverse pickup where available, and record collection. Factory1800 supplies a return reference if the partner supplies none. Physical receipt, inspection and stock disposition follow the existing returns workflow. An authorized Cashfree refund remains a separate operation and follows verified completion rules.

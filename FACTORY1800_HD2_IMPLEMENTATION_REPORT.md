# Factory1800 city-wise delivery · HD2 implementation

HD2 builds on the HD1 city, zone, pickup hub and managed rider registry. It adds **Admin → Logistics & Shipments → Same-day Delivery** and uses the existing Cashfree checkout, warehouse dispatch and shipment tracking flows.

## Configure delivery

1. In **Rider Management**, configure the hub’s city, zone, serviceable PINs and opening hours. Activate and make available the enrolled managed riders assigned to that hub.
2. In **Serviceable Locations**, configure the existing shipping method, its local origin and prepaid rider coverage. The origin name and city/state must match the pickup hub. Keep the shipping method’s PIN and existing eligibility rules in place.
3. In **Same-day Delivery**, explicitly map each eligible SKU to the hub where its available stock is physically held. Enter its preparation time per item. Catalogue inventory currently has one stock balance per variant, so HD2 supports one confirmed local stock origin for each variant. Existing inventory locks and counters remain authoritative.
4. Set rider job limits and add a window with its cutoff, active delivery capacity, delivery charge, free threshold and per-order rider fee. Enable a window only after its hub and coverage are ready. Allow the next-day alternative explicitly if it is supported. Window and hub hours are daily and use India time.
5. The reservations list shows active jobs. A reservation can move to another eligible rider at the same hub before active parcel assignment or dispatch. Transfer keeps the customer’s delivery window. After dispatch, the existing exception workflow applies.

## Checkout and fulfilment

The storefront offers a local window only after it establishes destination, local origin, payable basket, available stock, preparation time, hub hours, cutoff and available rider and hub capacity. Product pages show a provisional estimate after a signed-in shopper checks a PIN for a specific variant and quantity. Checkout recalculates the full basket and presents the earliest eligible window or an explicitly approved next-day alternative. When a local window is unavailable, the standard delivery choices remain available under their own rules.

The canonical checkout writer recalculates and reserves the accepted window in the same transaction as the order and stock reservation. The Cashfree Edge Function can start the provider session only after that transaction succeeds. There is no new COD path. One order reserves one rider job, even when staff split it into multiple parcels. The configured rider fee is recorded once on final fulfilment through the existing settlement data.

Capacity releases when the canonical order reaches completion or cancellation, or when Cashfree reconciliation closes an unpaid expired hold. Holds with an unresolved provider attempt remain reserved until reconciliation. The accepted window is stored with the order and appears in order details and customer tracking. Configuration changes do not rewrite existing promises.

## Readiness

This is a local implementation. No windows, SKU origins or rider limits are seeded by migration 110. No hosted schema, Cashfree configuration, SMS, logistics rollout or COD setting was changed. Live delivery, route scheduling and multi-warehouse stock allocation were outside HD2.

- [Database manifest](FACTORY1800_HD2_DATABASE_MANIFEST.md)
- [Test results](FACTORY1800_HD2_TEST_RESULTS.md)

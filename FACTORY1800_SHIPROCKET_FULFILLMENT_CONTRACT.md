# Factory1800 Shiprocket fulfilment contract

> **Retired.** This document records the earlier provider implementation. The current launch uses the [local delivery partner contract](FACTORY1800_LOCAL_DELIVERY_PARTNER_CONTRACT.md).

## Verified provider references

All routes below are relative to `https://apiv2.shiprocket.in/v1/external`. Shiprocket describes this as its account API. Calls made with valid credentials can change account data. The documented token lasts 240 hours. Factory1800 caches it for up to nine days per Edge worker, shares concurrent renewal, retries an authenticated read once after a 401, and backs off locally on 429. [Shiprocket API documentation](https://apidocs.shiprocket.in/) [Authentication helpsheet](https://support.shiprocket.in/support/solutions/articles/43000337456-shiprocket-api-document-helpsheet)

| Operation | Implemented request and fields |
| --- | --- |
| Authenticate | `POST /auth/login` with API-user `email` and `password`. Cache returned `token` server-side and send `Authorization: Bearer` on API calls. |
| Pickups | `GET /settings/company/pickup` reads `data.shipping_address` and checks the approved `pickup_location` and `pin_code`. |
| Couriers and rates | `GET /courier/serviceability/` with `pickup_postcode`, `delivery_postcode`, `cod`, `weight` and optional `length`, `breadth`, `height`, `declared_value`. Read `data.available_courier_companies` containing `courier_company_id`, `courier_name`, `rate` or `freight_charge`, `cod_charges`, `cod`, `etd`, `is_surface`, `min_weight`, `charge_weight` and available pickup fields. |
| Forward create | `POST /orders/create/adhoc` with stable merchant `order_id`, `order_date`, approved `pickup_location`, billing and shipping snapshots, `order_items`, `payment_method`, `sub_total`, `shipping_charges` and dimensions in cm and kg. Store returned `order_id` and `shipment_id` separately. |
| Recovery and detail | `GET /orders?search=…&per_page=25` with exact `channel_order_id` match and one shipment. `GET /orders/show/{id}` for payment method and total. `GET /shipments/{id}` verifies order and shipment identity and reads status, AWB, pickup, document links and reported charges. |
| AWB | `POST /courier/assign/awb` with `shipment_id` and staff-selected `courier_id`. Validate `awb_assign_status` and `response.data` with shipment, courier, AWB and COD flag. |
| Pickup and documents | `POST /courier/generate/pickup`, `POST /courier/generate/label` and `POST /manifests/generate`, each with `shipment_id` array. Pickup requires AWB; manifest requires pickup. Read `pickup_status`, `response.pickup_token_number`, `label_url` and `manifest_url`. |
| Tracking | `GET /courier/track/shipment/{shipment_id}` uses `tracking_data.shipment_status`, `shipment_track` identity, timestamped `shipment_track_activities`, ETA and an allowlisted tracking link. |
| Cancellation | `POST /orders/cancel` with internal-to-Shiprocket order IDs in `ids`. HTTP acceptance leaves cancellation pending. Confirm pre-dispatch cancellation on the matching shipment detail or authenticated tracking read. |
| NDR | `GET /ndr/{AWB}` reads a matching shipment’s exception. `POST /ndr/{awb}/action` supports `re-attempt` and `return` with verified staff comments. The operation claim prevents sending an ambiguous write again. |
| Reverse | `POST /shipments/create/return-shipment` with distinct merchant identity, validated customer pickup and warehouse return destination, approved item quantities, parcel measurements, `payment_method=Prepaid` and explicit `request_pickup`. Read `payload.order_id`, `shipment_id`, `awb_code` and pickup evidence. |
| COD remittance | Use verified AWB-level merchant reports for evidence entry. Record collection, remittance, charges, date and bank/settlement reference separately. Automated remittance API ingestion is gated. |

[Official pickup request](https://www.postman.com/shiprocketdev/shiprocket-dev-s-public-workspace/documentation/qu05zax/shiprocket-api?entity=request-8407119-3b9e3a84-7036-47f3-a79f-4d7180c349c5) [Official shipment detail](https://www.postman.com/shiprocketdev/shiprocket-dev-s-public-workspace/documentation/qu05zax/shiprocket-api?entity=request-8407119-a9913eaf-94ba-4012-a105-9687fddc7221) [Official tracking request](https://www.postman.com/shiprocketdev/shiprocket-dev-s-public-workspace/documentation/qu05zax/shiprocket-api?entity=request-8407119-90b90e09-21ce-4915-856d-a1f83e2bdde6) [Official NDR action](https://www.postman.com/shiprocketdev/shiprocket-dev-s-public-workspace/http-request/8407119-fc9df311-0da1-47e3-837c-fabac3553425) [Shiprocket reports](https://support.shiprocket.in/support/solutions/articles/152000000844)

## Booking, tracking and handover

Booking progresses from creating to booked and then through AWB assignment and pickup. Retain the original merchant reference and reconcile provider read paths for timeouts or ambiguous responses. Staff may download verified existing label and manifest references. Cancellation moves through cancellation pending and requires authenticated carrier confirmation before changing the local parcel or allowing ordinary order cancellation. A cancelled parcel may be voided for repacking under the existing rules. An order with a conflicting booking retains its inventory hold.

The callback path is `/functions/v1/carrier-events`. Configure the documented `x-api-key` token. Successful processing returns 200. The callback records sanitized AWB, provider order ID, shipment status code and timestamp, then reads the linked shipment through the authenticated API. The shipment status code is separate from the webhook’s `current_status_id`. Use a callback URL that excludes the provider’s prohibited substrings. [Shiprocket API webhook guidelines](https://apidocs.shiprocket.in/)

The explicit parcel transition graph distinguishes booking and pickup, physical handover, transit, delivery, delivery exception, cancellation and RTO. A scan before local warehouse handover becomes a reconciliation exception. Each sale inventory movement is owned by the existing Phase 2B handover action. Later carrier updates can advance delivery after handover. Only completion of every active parcel advances the parent delivery. RTO and reverse scans provide operational evidence. Warehouse receipt, inspection, stock movement, customer returns, COD collection and refunds use separate authorized transactions.

## Amounts

The customer pays the accepted Phase 2A amount including the original free-shipping threshold. Checkout uses a configured weight estimate. Booking checks the actual package and stores provider charges separately. For prepaid multi-parcel shipments, weighted cumulative allocation of each retained line’s tax-inclusive net paise preserves exact totals across parcels. The first packed parcel carries shipping once. Single-parcel COD requires the retained order total and a matching provider total before AWB. Multi-parcel COD is gated from provider booking and keeps its manual workflow. RTO, reverse and weight-discrepancy fees require separate documented carrier evidence and do not alter the customer quote.

## Recovery

- Restore authorized reads and refresh the existing package after a timeout. The provider’s merchant order lookup, shipment detail and AWB history can recover IDs, pickup and document references. Investigate claims with no confirmed match in the merchant dashboard before approving any replacement process.
- Keep provider writes disabled during an outage. Orders with no conflicting provider booking can use the authorized manual workflow. Open booking claims stay blocked until carrier evidence resolves the conflict.
- RTO inspection consumes the exact dispatched line quantities as saleable, damaged, quarantined or missing. Only physically inspected saleable quantities can increase stock. Missing or overlapping returned stock remains in the warehouse queue.
- Label and manifest URLs are scoped to logistics staff. Customer views use the owner projection and only expose shipment milestones and allowed courier tracking links.

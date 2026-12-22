# Factory1800 Shiprocket migration manifest

> **Retired.** This document records the earlier provider implementation. The current launch uses the [local delivery partner contract](FACTORY1800_LOCAL_DELIVERY_PARTNER_CONTRACT.md).

Baseline 001–086 is preserved. Apply these forward-only migrations in sequence.

| Migration | Scope |
| --- | --- |
| [087](supabase/migrations/202612210087_shiprocket_booking.sql) | Private carrier policy, stable merchant reference sequence, forward operation claims and provider mapping extensions. An existing package receives one authoritative `shipments` row. Guards prevent overlapping manual/provider booking and local cancellation or repacking while a carrier booking is unresolved. |
| [088](supabase/migrations/202612210088_shiprocket_tracking.sql) | Verified carrier outcomes, event deduplication, owner tracking, customer notifications, guarded parcel and parent delivery, and protection against refunding a pre-handover Cashfree cancellation before carrier confirmation. |
| [089](supabase/migrations/202612210089_shiprocket_reconciliation.sql) | Sanitized callback inbox, serviceability eligibility, provider cancellation confirmation, exception queue and private COD remittance evidence. |
| [090](supabase/migrations/202612210090_shiprocket_reverse.sql) | One reverse booking per approved item-level return, protected forward/reverse identities and manual scheduling conflict guard. Existing return review, physical receipt and refund transactions retain their authority. |
| [091](supabase/migrations/202612210091_shiprocket_exceptions.sql) | Staff-confirmed, deduplicated NDR requests and item-level RTO inspection. Saleable quantities enter inventory once after physical receipt and validated disposition. |

| Identifier | Location |
| --- | --- |
| Factory1800 order UUID and display reference | `orders.id` and `orders.order_number` |
| Package, product quantities and shipment | `core_packages`, `core_package_items`, `shipments.package_id` and `shipments.id` |
| Merchant reference, external order and shipment, courier, AWB and pickup reference | `core_shipment_provider_records` |
| Raw status code and event time | `shiprocket_inbox` and `core_shipment_provider_events` |
| Private label and manifest links | `core_shipment_provider_records` staff projection only |
| Separate reverse shipment and approved items | `shiprocket_reverse_bookings`, linked to `return_requests` and derived from `core_return_lines` |
| Remittance, bank reference and reconciliation status | `shiprocket_cod_remittances`, keyed by AWB and bank/settlement reference |

Provider, operation, receipt and remittance tables are private with RLS. Owner projections expose sanitized status and timestamp. Existing inventory transactions account for package sales and physically inspected saleable returns. Keep migration history and shipment evidence if carrier writes are disabled. Disable the relevant application flags and continue authorized reads for existing bookings during reconciliation.

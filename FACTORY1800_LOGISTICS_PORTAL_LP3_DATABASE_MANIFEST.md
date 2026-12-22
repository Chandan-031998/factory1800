# Factory1800 LP3 database manifest

Forward migration [202612220106_logistics_delivery_and_returns.sql](supabase/migrations/202612220106_logistics_delivery_and_returns.sql) preserves migrations 001–105.

| Object | Purpose |
| --- | --- |
| `core_lp3_cases` | Versioned proof and exception cases attached to LP2 assignments, plus versioned reverse pickups attached to existing returns and delivery partners |
| `core_lp3_events` | Operation receipts, previous and new state, actor, timestamp, private evidence link and fixed customer message where applicable |
| `core_lp3_action` | Partner operations and MFA-gated staff review. Uses an order lock, current ownership checks, expected revision and idempotent operation ID |
| `core_lp3_partner_cases` | Partner-owned, paged cases with redacted terminal history and stage-scoped pickup address |
| `core_lp3_admin_cases` | Staff queues, timelines and evidence references with order-management authorization and MFA |
| `core_schedule_local_return` | Preserves canonical return scheduling. Creates or supersedes a partner assignment only when the LP2 gate is enabled for an enrolled partner |
| `core_logistics_shipment` | Preserves staff shipment operations and directs resolution of managed partner reports to the LP3 review |
| `track_my_order` | Extends the existing order-owner projection with return references, status and fixed progress messages |
| Shipment and return guards | Prevent staff and partner changes from bypassing a submitted proof review or the recorded reverse/RTO custody stages |

The existing private `logistics-evidence` bucket is reused. Partner evidence paths are scoped by uploader, case type and current assignment. JPEG, PNG and WebP images of 1 byte through 10 MiB are required at submission. Existing staff attachment formats remain supported. Linked files, audit events and prior assignment history remain available to authorized staff. Both new tables use RLS and have no direct application-role grants.

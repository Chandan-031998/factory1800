# Factory1800 LP2 database manifest

Migration `202612220105_logistics_partner_operations.sql` is forward-only. Migrations 001–104 are preserved. Existing orders, shipments, packages, warehouse inventory and partner registry remain authoritative.

| Object | Purpose | Access |
| --- | --- | --- |
| `core_lp2_settings` | Global operational switch, initially false | Database owner |
| `core_lp2_enrolled_partners` | Partner registry allowlist, initially empty | Database owner |
| `core_lp2_assignments` | Versioned per-shipment response, instructions, pickup fields and supersession | Scoped RPCs |
| `core_lp2_events` | Unique operation receipt, actor, request, previous and new state, public message and timestamp | Scoped RPCs |
| `core_lp2_access()` | Reports current session eligibility | Authenticated |
| `core_lp2_shipments(queue, search, page, target)` | Own current and permitted historical shipments, 25 rows per page | Enrolled approved active partner with verified email and AAL2 |
| `core_lp2_act(target, operation, action, version, details)` | Versioned assignment, pickup and routine tracking operations | Same partner, current assignment only |
| `core_lp2_admin_history(target)` | Parcel assignment history, actors and private operational details | Order managers with MFA |
| `core_logistics_read(..., assignment)` | Adds optional response and pickup filters to the Admin queues | Order managers with MFA |
| `core_fulfilment_operation(...)` | Records a versioned assignment after the existing warehouse action succeeds | Order managers with MFA |
| `track_my_order(text)` | Adds safe tracking attribution and picked-up messages to existing owner-only tracking | Authenticated order owner |

The four LP2 tables have RLS enabled and no direct application-role grants. Internal helpers and the canonical dispatcher are private. For routine transit only, the dispatcher checks a pending audit event inserted by the scoped partner RPC in the same transaction. The event must match the actor, operation ID, shipment, order and valid next milestone. The RPC locks the parent order before its assignment review, checks access again, and returns the saved result on an identical retry. One partial unique index enforces one current assignment per shipment.

The migration and fixture test use only existing logistics/purchase schemas and isolated synthetic data. During an approved rollout, turning the global switch off or removing an enrollment stops new operational partner requests and preserves audit history.

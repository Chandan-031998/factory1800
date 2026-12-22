# Factory1800 Logistics Partner Portal LP2 implementation

LP2 connects the separate `factory1800-logistics` portal to the existing Logistics & Shipments workspace and customer tracking in `fact18`. Each assignment is attached to an existing parcel. Admin can reassign the parcel while preserving its shipment and assignment history.

## Workflow

1. Warehouse staff assign a paid, packed parcel in Logistics & Shipments. They can record separate instructions for the assigned partner.
2. An eligible partner opens Assigned Shipments, searches by the order number, tracking reference or destination city, and accepts or declines the assignment. Declines require a reason. Admin can filter by response and review the reason and assignment history on the parcel.
3. Pickup Management shows accepted parcels awaiting collection. The partner can provide a pickup time, report a delay or acknowledge collection when staff have marked the parcel ready. Staff verify physical handover through the existing warehouse transaction. That transaction commits stock exactly once and enforces configured evidence requirements.
4. Active Deliveries lets the partner record picked up, in transit and out for delivery after verified handover. Staff handover establishes custody. The partner's picked-up message is optional, and in transit must precede out for delivery.
5. Admin sees partner activity and timestamps on the parcel. Order Details and Track Order show customer-safe messages with staff or partner attribution. They refresh while the order is in progress.

## Access and rollout

The operational switch defaults off and the registry allowlist begins empty. Access requires the switch, enrollment, an active and approved partner membership, a verified email and an AAL2 session. Recipient contact and address appear only on the current accepted parcel during authorized delivery after handover. Completed and reassigned history is redacted, and suspension blocks access.

The forward migration adopts still-packed, pre-dispatch manual assignments that have no retired courier record. Existing in-flight shipments stay in the staff workflow. Admin retains manual fallback and final delivery authority. Hosted Supabase, production Cashfree, live COD and Vendor activation were outside this local phase. The shared Supabase Auth recovery configuration continues to apply to portal password resets.

See the database manifest, connection matrix and test results for the exact access contract and local verification.

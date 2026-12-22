# Factory1800 Admin, partner and customer connection matrix

| Event | Admin and warehouse | Logistics partner | Customer |
| --- | --- | --- | --- |
| Assign or reassign | Order manager selects partner, provides pickup location and optional partner instructions | New assignment appears only to its current eligible partner. A previous assignment remains in redacted history. | Existing shipment reference and customer-safe progress |
| Accept or decline | Response filter and per-parcel audit. Authorized staff handle reassignment. | Accept or provide a decline reason on the current version | Existing customer-safe tracking |
| Availability or delay | Pickup schedule, reported delay and operational notes | Submit availability or a reason for delay | Existing customer-safe tracking |
| Ready and acknowledged | Staff mark ready. Partner acknowledgement and time appear in the parcel. | Acknowledge collection for the accepted, ready parcel | Existing customer-safe tracking |
| Physical handover | Staff verify packing, payment and applicable evidence. The guarded transaction commits stock. | Routine milestones and necessary delivery contact become available on the authorized active parcel | Staff-recorded shipped milestone |
| Picked up, in transit, out for delivery | Latest update and actor in the assignment audit, with parcel status in the existing queue | Submit the permitted next milestone | Same customer-safe message and partner attribution |
| Delivered or exception | Existing staff procedures, proof and exceptions | Read scoped progress and redacted completed history | Existing staff-published delivery or exception status |
| Return or settlement | Existing staff controls | No LP2 mutation | Existing owner-scoped return workflow |

The portal polls scoped shipment RPCs every 12 seconds. The Admin parcel and customer pages refresh on their existing scoped polling or invalidation paths. Private pickup notes, supporting documents, partner costs and settlements stay outside customer tracking.

## LP3 delivery and returns

| Event | Admin and warehouse | Logistics partner | Customer |
| --- | --- | --- | --- |
| Proof submitted | Review private evidence and prior revisions | See pending review and follow correction requests | Existing parcel status |
| Proof approved | Verify the canonical delivered transition per parcel | See verified delivery in completed history | See verified delivery. The order completes when all applicable parcels are delivered. |
| Delivery exception | Investigate, approve reattempt or issue return instructions | Submit numbered attempts with reasons and necessary private evidence | Staff-approved messages |
| Return to origin | Verify warehouse receipt and inspect the parcel | Acknowledge instructions, record transit and report handover | Approved return and receipt messages |
| Reverse pickup | Schedule an approved return and verify handover | Accept or decline, confirm availability, collect with evidence and record transit | Return reference and customer-safe tracking |
| Inspection, disposition and refund | Existing warehouse and finance authorizations | Read scoped custody history | Existing owner-scoped return status |

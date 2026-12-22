# Factory1800 Logistics Partner Portal LP3 implementation

LP3 connects delivery confirmation, proof, delivery exceptions, return to origin and reverse pickup across the existing Admin, customer storefront and independent Logistics Partner Portal. Migration 106 extends the shared backend. The partner portal keeps the LP2 enrollment switch, verified email and MFA requirements.

## Delivery and evidence

Partners submit proof from the active parcel. The record includes the shipment reference, delivery time, delivery method, acknowledgment, one private photo or signature image and optional remarks. Staff review it under **Logistics & Shipments → Proof of Delivery**. They can approve, reject or request corrections. Approval runs the canonical per-parcel delivered transition. A split order reaches delivered after all applicable parcels pass that transition.

Proof remains private. Staff and the current authorized uploader can request 120-second previews under Storage policies. Completion, reassignment and suspension remove eligibility for new partner previews. An issued URL remains usable until expiry.

## Exceptions and return to origin

Structured partner reports appear in **Delivery Exceptions**. Staff can investigate, schedule a reattempt or issue return instructions. A reattempt creates another numbered attempt when reported. The partner acknowledges the return, records transit and reports warehouse handover. Staff then verify receipt. The existing warehouse inspection and disposition workflow controls stock restoration.

## Customer returns

Admin uses the existing approved-return pickup scheduler. An operationally enrolled partner receives the assignment while the gate is enabled. The partner can accept or decline, confirm availability, upload collection evidence, record reverse transit and report warehouse handover. Staff verify receipt against the existing return and can record subsequent inspection and disposition there. The customer sees approved progress messages on Order Details and Track Order.

## Rollout

LP3 is local. Hosted Supabase, external partner operations, production Cashfree, new COD and Vendor activation were outside this phase. Proof or contact data stays outside customer tracking. Partner settlements, advanced operational reports and notifications remain LP4 scope.

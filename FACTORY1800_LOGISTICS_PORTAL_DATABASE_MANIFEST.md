# Logistics Partner Portal database manifest

Apply migration [104](supabase/migrations/202612220104_logistics_portal_lp1.sql) after migration 103 on an approved isolated project. Migrations 001–103 remain unchanged. A fresh environment needs the original Supabase Auth and Storage schemas and the versioned Seller prerequisites before migration 023.

| Addition | Purpose |
| --- | --- |
| core_logistics_applications | One reviewed membership per verified Auth user. Links the existing delivery partner after approval or accepted invitation. |
| core_logistics_portal_invites | AAL2 staff-issued, expiring, one-use invitation bound to an existing partner and verified email. |
| core_logistics_application_documents | Application file registry keyed by Auth owner and object path. |
| logistics-applications private Storage bucket | Pending applicant upload in their own namespace, applicant read of linked documents, scoped AAL2 staff review and MIME/file-size limits. |
| LP1 RPCs | Explicit authorization with security-definer search paths, grants restricted to authenticated callers, and no exposed table grants. |

Existing operational tables cover delivery_partners, core_logistics_partner_profiles, core_logistics_origins, core_logistics_coverage, orders, core_fulfilments, core_packages, core_package_items, shipments, core_manual_shipment_details, core_logistics_bookings, core_logistics_parcel_costs, core_logistics_exceptions, return_requests, core_logistics_reverse, and the existing logistics partner settlement lines and payments. Existing logistics-evidence and logistics-partner-documents buckets keep their prior staff permissions. The portal uses its own applicant bucket because the existing buckets contain operational material.

Existing dispatch RPCs validate verified payments, packing, proof, courier booking state and physical handover before inventory movement. Membership and application tables leave those RPCs and existing Admin MFA requirements intact. [Existing logistics database dependencies](FACTORY1800_LOGISTICS_DATABASE_DEPENDENCIES.md)

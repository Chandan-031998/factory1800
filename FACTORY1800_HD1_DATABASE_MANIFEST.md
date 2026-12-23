# Factory1800 managed riders · HD1 database manifest

Keep migrations 001–107 intact. This checkout already contains migration 108 for Admin portal enrollment. Apply pending migrations in order, with [108](supabase/migrations/202612220108_logistics_portal_admin_enrollment.sql) before [109](supabase/migrations/202612230109_hd1_managed_riders.sql). For a fresh database, follow the original Seller baseline prerequisite before migration 023.

| Database object | Purpose |
| --- | --- |
| `delivery_partners.partner_kind` | Adds `managed_individual_rider` alongside the existing partner kinds. A registry trigger prevents changing legacy records into managed riders or changing a managed rider’s type through the generic editor. |
| `core_hd1_cities`, `core_hd1_zones`, `core_hd1_hubs` | Approved city/state, zone PIN coverage and daily hub hours. A rider’s assigned hub must belong to their zone. |
| `core_hd1_riders` | Links the approved application and partner record, generates a unique Rider ID, and stores availability, vehicle information, joining date and assigned zone and hub. |
| `core_hd1_rider_payouts` | Stores optional payout details with no direct client access. The Admin directory only receives the last four account digits. |
| `core_logistics_portal_invites` | Reuses the email-bound invitation store for rider recruitment. Rider invitations expire and are single-use. Accepting one does not approve an application. |
| `core_logistics_application_documents` | Adds driving-licence and image-only profile-photo types within the existing private bucket. |
| `core_hd1_admin(text,jsonb)` | Admin and MFA required. Reads, validates and audits rider/network updates and issues invitation links. |
| Existing profile, invitation, dispatch and reverse pickup RPCs | Preserve the existing client entry points. Their underlying implementations remain private. Managed-rider assignment validation runs before the original canonical operation. |

The new tables enable RLS and revoke direct application-role access. Existing private document policies and five-minute signed previews still apply. Rider mutations write audit metadata without including payout numbers, home addresses or document URLs.

Before applying to an approved environment, verify the target migration history and take the normal database and private Storage backups. Apply the backend before serving updated frontends. Validate with a synthetic rider and leave rollout settings at their approved values. Migration 109 does not seed cities or riders and does not change the pilot switch, allowlist, Cashfree, SmsHorizon or COD settings.

For rollback of a frontend build, restore the previous compatible frontends. Pause new rider dispatch through the existing operational controls if needed. Keep rider records linked to their shipment history and use a reviewed forward database correction for a schema defect.

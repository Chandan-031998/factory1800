# Factory1800 hyperlocal database manifest

The database migration ceiling for this handoff is **113**. The PWA uses the existing Supabase Auth, PostgREST, Storage and database contracts. It adds no tables, database functions, policies or provider configuration.

| Version | Migration | Responsibility |
| --- | --- | --- |
| 107 | [Partner reporting and notifications](supabase/migrations/202612220107_logistics_reporting_and_notifications.sql) | Own statements, eligible charges, transaction history and in-app notifications |
| 108 | [Portal enrollment](supabase/migrations/202612220108_logistics_portal_admin_enrollment.sql) | Staff-controlled operational enrollment |
| 109 | [HD1 managed riders](supabase/migrations/202612230109_hd1_managed_riders.sql) | Individual riders, cities, zones and hubs |
| 110 | [HD2 same-day delivery](supabase/migrations/202612230110_hd2_same_day_delivery.sql) | Local eligibility, inventory/capacity coordination and accepted promises |
| 111 | [HD3 rider workspace](supabase/migrations/202612230111_hd3_rider_workspace.sql) | Own rider dashboard and assignment window reads |
| 112 | [HD4 delivery OTP](supabase/migrations/202612230112_hd4_delivery_otp.sql) | Expiring parcel challenges, private verification and staff proof review |
| 113 | [HD5 rider finance](supabase/migrations/202612230113_hd5_rider_finance.sql) | Rider rates, ledger holds, read-only earnings and gated future collection |

The final local run applied migrations 110–113 to a disposable, previously migrated baseline through 109. The test entry point is [the final hyperlocal acceptance suite](supabase/tests/core_hyperlocal_final_acceptance.sql). It runs the HD5 suite and inherited HD1–HD4, LP1–LP4 and warehouse and inventory regressions before the integrated same-day workflow.

The protected reads continue to enforce partner enrollment, active membership, verified identity and required MFA. Fulfilment, OTP and finance mutations remain server-authorized. Signed evidence URLs, customer contact data, Auth responses and financial records are outside the service worker cache. Existing hosted migration state was outside this local verification.

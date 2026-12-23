# Factory1800 mobile rider portal · HD3

HD3 extends the existing `factory1800-logistics` web application. The production route remains [Factory1800 Logistics sign-in](https://logistics.shopfactory1800.com/login). The implementation and verification are local. Deployment and hosted database changes are outside this handoff.

## Rider experience

- Login, registration, email verification, password recovery, invitations and MFA use the existing Supabase Auth and portal onboarding flows. Individual riders can use the existing managed-rider application.
- On phones and tablets up to 790 px, Home, Jobs, Earnings, Notifications and Profile are fixed to the bottom edge with safe-area padding. Larger screens use a navy rail. Account security, transaction and settlement history, returns, and existing deep links are reachable from the new navigation.
- Home puts the current job first. Availability is the managed rider's saved assignment availability. Connectivity is reported separately. Assignment and completion counts for today use India time. Pending and active totals use the current shipment queues. Eligible earnings are charges eligible under the existing settlement rules and awaiting settlement.
- Jobs use delivery cards with an order reference, parcel reference, status, service area, pickup information and the accepted HD2 window when one exists. Job categories lead to the existing queues and case history. The completed queue retains previous assignment records alongside completed deliveries.
- Existing actions cover acceptance, decline, pickup availability, collection acknowledgement, transit, failed attempts, delays and proof submission. Directions and customer calling are available from shipment details when the existing shipment API authorizes contact. Proof and exceptions continue through the existing review workflow.
- Operational actions use a synchronous submission lock and retain the original operation ID for the same failed attempt. A successful response precedes success feedback. The interface blocks action submissions while offline and offers retries for failed reads.

## Interface details

The portal uses a navy rail and brand header (`#122841`), a neutral canvas (`#F1F4F7`), white panels and a blue primary action (`#173F67`). Delivery status appears as text on each card. Rider availability has its own online and offline colors. Primary controls use 44 px minimum targets and the five mobile navigation destinations use 52 px targets.

## Database and permissions

Migration [111](supabase/migrations/202612230111_hd3_rider_workspace.sql) adds two read-only RPCs after HD2. Existing RPC signatures and warehouse, inventory, payment, refund and settlement write workflows are preserved.

| RPC | Authorized output |
| --- | --- |
| `core_hd3_home()` | Own operational counts, settlement-eligible charges and a current assignment summary without contact fields |
| `core_hd3_job_windows(uuid[])` | Accepted HD2 windows for up to 26 of the signed-in partner's own assignments. Hub names follow current assignment visibility. |

Both functions resolve partner identity through the existing LP2 operational gate, including enrollment, approval, active status and MFA. They grant execution to authenticated sessions. Existing LP2 rules control the release of recipient data and verified warehouse handover still controls inventory commitment. GPS tracking and route optimization are outside HD3.

## Screenshot evidence

All screens use synthetic fixture data.

| Width | Dashboard |
| --- | --- |
| 320 px | [Phone](artifacts/hd3/dashboard-320.png) |
| 360 px | [Phone](artifacts/hd3/dashboard-360.png) |
| 390 px | [Phone](artifacts/hd3/dashboard-390.png) |
| 430 px | [Phone](artifacts/hd3/dashboard-430.png) |
| 768 px | [Tablet](artifacts/hd3/dashboard-768.png) |
| 1440 px | [Desktop](artifacts/hd3/dashboard-1440.png) |

- [Jobs at 390 px](artifacts/hd3/jobs-390.png) and [delivery details at 390 px](artifacts/hd3/delivery-detail-390.png)
- [Sign-in](artifacts/hd3/login-320.png), [registration](artifacts/hd3/register-320.png), [verify email](artifacts/hd3/verify-email-320.png) and [password recovery](artifacts/hd3/forgot-password-320.png) at 320 px
- [Test results](FACTORY1800_HD3_TEST_RESULTS.md)

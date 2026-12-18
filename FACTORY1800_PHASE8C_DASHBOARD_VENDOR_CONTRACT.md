# Factory1800 Phase 8C-2A Seller Dashboard KPI contract

## Entry point and authorization

```sql
public.vendor_dashboard_summary(target uuid, start_day date, end_day date) returns jsonb
```

Send `{ target: <vendor UUID>, start_day: "YYYY-MM-DD", end_day: "YYYY-MM-DD" }` with the signed-in Seller session. The server derives identity from Auth and verifies that its membership belongs to the requested approved Vendor using `vendor_operational_member`. An unapproved, missing or foreign membership is denied with `42501`. Anonymous clients cannot execute the RPC. Operational summary helpers have no browser execute grant. Keep the distinct onboarding and support contracts for eligible non-approved users.

`start_day` and `end_day` are inclusive dates in Asia/Kolkata. The server uses midnight at the start and exclusive midnight after the end for timestamp fields. Reversed, missing and over-366-day ranges get `22023`. `as_of` identifies the query snapshot time. Current fields and all-cycle amounts are independent of the chosen dates. Period counts use the relevant event timestamp.

## Exact response

All counts are JSON integers. Monetary fields under `settlements` are signed or nonnegative decimal strings in **integer INR paise**, as applicable. Parse with `BigInt` or an equivalent exact decimal type and format for display. The other scalar fields are strings.

| Field | Shape and scope |
| --- | --- |
| `vendor_id`, `as_of`, `start_day`, `end_day` | Owned Vendor UUID, ISO timestamp, and requested dates. |
| `current.datasets` | `{submitted, under_review}`. Owned `vendor_products` in those exact current states. Add for “Submissions awaiting review.” Excludes drafts, corrections and final decisions. |
| `current.assignments` | `{active, pending_confirmation, unavailable_variants}`. Active assignment UUIDs have `ended_at IS NULL`. Pending also has `confirmed_at IS NULL`. Unavailable variants are active variants on confirmed active assignments with on-hand minus reserved stock at or below zero; no inventory row means zero. |
| `current.fulfilments` | `{new, preparing, ready_for_pickup}`. Owned catalogue work UUIDs. New matches `new`; preparing matches `accepted,processing,packed`; ready matches `ready_to_ship`. |
| `current.shipping` | `{scheduled, collected_for_inspection, in_transit}`. Owned Factory1800 catalogue shipment UUIDs. Scheduled has a booking and no handover on work still ready for pickup. Collected has handover and no inspection result on work still ready for pickup. In transit matches `dispatched,in_transit`. |
| `current.open_returns` | Owned return UUIDs in `requested,vendor_review,approved,picked_up,received,inspected,refund_pending`. |
| `current.released_studio_work` | Production UUIDs with `released_at`, status `confirmed` or `in_production`, and the Vendor’s selected assignment. |
| `current.quotes_awaiting_vendor` | Quote UUIDs in effective `awaiting_vendor_response` from `commercial_quote_list('vendor', target)`. The list excludes expired offers from this state. |
| `period` | `{fulfilments_created, deliveries_completed, returns_opened}`. Catalogue work `created_at`, catalogue work `delivered_at`, and Vendor return case `created_at`, respectively. Delivery events count even if the record subsequently changes status. |
| `settlements` | Exactly `catalog_settlement_list('vendor', target)->'summary'`, on all statement cycles with no search or state filter. Fields below. |

| Phase 6 field | Display and definition |
| --- | --- |
| `eligible_paise` | Eligible unposted earnings. Phase 6 approved earning eligibility, including delivered catalogue work and lines, paid parent, return handling/window, completed delivery day and no duplicate earning. |
| `awaiting_paise` | Awaiting settlement payment. Pending plus failed net payable. |
| `processing_paise` | Processing settlement payments. |
| `confirmed_paise` | External payments with exact confirmed amount. |
| `outstanding_paise` | Pending, failed, processing and disputed net payable. Eligible unposted earnings are separate. |
| `disputed_paise` | Disputed balance. This is a subset of outstanding. |
| `deductions_paise` | Recorded deductions on Phase 6 statement rows. |
| `historical_confirmations` | Integer count of completed statements with unknown exact confirmed amount. If the exact total is zero and this count is positive, display the confirmed amount as unavailable alongside the historical count. |

The aggregate comes from all authorized rows. The response contains counts, timestamps, one owned Vendor UUID and exact financial totals. Customer contacts, bank information, Storage paths, Admin notes and margins are outside this contract.

## Seller cards and charts

| Previous dashboard dependency or label | Replacement |
| --- | --- |
| Direct assigned product/inventory counters | Active assignments, pending confirmations and unavailable variant counts. Deep-link to the Windows assignment queue, using its supported filter. |
| Product uploads or first page of product review | Submitted and under-review dataset counts. Open the matching Seller review workspace. |
| Direct order/shipment joins or the first page of work | Current workload from `current.fulfilments` and pickup milestones from `current.shipping`. Use [the security contract](FACTORY1800_PHASE8C_SECURITY_VENDOR_CONTRACT.md) for drill-down and owned order identity. |
| Orders/sales tiles using mixed date or status scopes | Label created fulfilments, completed deliveries and opened returns as period event counts. Keep current workload in another labelled section. |
| Pending quotes and Studio work inferred from list length | Use awaiting Vendor response and released work from the snapshot. |
| Earnings inferred from invoice totals or unscoped transactions | Use eligible earnings and the Phase 6 balances. Keep invoice claims in their existing workspace. |
| One combined payout/receivable total | Use separate pending/failed, processing, disputed, outstanding and exact confirmed amounts. Include the legacy unknown count. |

A current workload chart can compare the `new`, `preparing` and `ready_for_pickup` counts with a numerical label on each bar. A period chart can show one bar each for the period event counts. They use different timestamps and may include some of the same work. A daily time series is outside the Seller response. Avoid drawing financial totals as a stacked sum because disputed, outstanding and confirmed figures have different meanings.

## Vendor integration checklist

1. Call the RPC once for the selected range and authenticated Vendor. Keep current status separate from dated counts. Use Vendor date inputs in Asia/Kolkata and retain exact strings until formatting.
2. Replace headline totals derived from direct reads or paginated lists. Retain scoped detail endpoints and existing write calls. Verify the Windows navigation and filters for order, shipment, return, quote, Studio and settlement workspaces.
3. Test two actual staging Vendor tenants, eligible unapproved personas, more than 25 rows, an IST midnight boundary, exact large amounts and a legacy confirmation without an amount. Confirm drill-down scope agrees with the server and no sensitive fields enter browser logs.
4. Review migrations 048–055 and Phase 8C staging sequencing before installing 058 in a separate staging environment. The new function does not replace the prior Windows client transitions or authorize applying the restrictive migration 057 to a linked environment.

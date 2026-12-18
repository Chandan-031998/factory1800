# Phase 8C C6E final Seller security audit

## Classification

**C. Backend contract changes or the exact migration 057 reference are required before compatibility can be confirmed.** `202612180057_vendor_security_browser_cutover.sql` is absent from this repository, so its exact grants and allowlists could not be audited locally.

## Confirmed replacements

Orders/shipping use `vendor_fulfilment_list`; returns use the restricted projection; banking uses status/save RPCs; verification documents use status/storage/register plus Edge signing; onboarding submission uses status/submit RPCs; the approved dashboard uses `vendor_dashboard_summary`; and C6D routes have no database access.

## Remaining findings

| Severity | Active area | Finding | Required action |
| --- | --- | --- |
| P0 | migration comparison | Migration 057 SQL is unavailable locally. | Supply the exact migration and staging schema/grants; compare every remaining direct dependency before cutover. |
| P1 | notifications | `vendorNotifications.ts` still selects `vendor_notifications(*)`. | Replace with an explicit permitted notification projection or confirm the 057 column allowlist. |
| P1 | onboarding/settings | `vendorOnboarding.ts` reads `vendors(*)` and writes retained onboarding/address/category/agreement fields. | Confirm exact retained 057 grants and narrow vendor projection where permitted. |
| P1 | settlements | `vendorSettlements.ts` reads settlement-linked transaction rows directly. | Confirm 057 projection/grant or extend the authorised settlement statement contract. |
| P1 | assignment inventory | `catalogAssignments.ts` directly reads assignment rows. | Confirm the documented assignment grant remains retained after 057. |
| Shared staging | signers/Vault | Migration 056, bank Vault prerequisite, verification signer and migration history reconciliation are not locally verifiable. | Execute the shared staging plan before separate 057 cutover. |

No browser service-role credential was found. Local tests do not prove RLS, foreign-tenant denial, storage ownership, signers or pending-request cache clearing.

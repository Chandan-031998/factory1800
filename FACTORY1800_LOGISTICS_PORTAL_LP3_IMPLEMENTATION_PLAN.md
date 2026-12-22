# Factory1800 Logistics Partner Portal LP3 plan

## Entry criteria

Complete the LP1 staging and security review and verify LP2 against an isolated Supabase test project with two partner accounts and separate staff and buyer roles. Verify revocation, MFA, cross-partner isolation, contact redaction and fallback before opening any operational enrollment.

## Proposed scope

1. Define partner delivery-evidence submission and staff review using the existing private shipment evidence workflow. Scope storage objects and preview links to the current assignment and the appropriate staff roles. Apply retention and document-access rules.
2. Define final delivery confirmation, proof requirements and recovery for missing evidence. Route approved final transitions through the existing shipment workflow with transactional idempotency, per-parcel audit and controlled customer messages.
3. Add structured exceptions for failed delivery, delay and return-to-origin. Specify allowed next states, staff responsibility and messages for each case.
4. Connect partner reverse pickups to approved returns. Record collection and evidence against the existing return. Continue staff inspection and disposition before any stock or refund action.
5. If approved for LP3, expose a read-only partner settlement view from the existing finance records with partner isolation and explicit field redaction.

Verify cancellation and reassignment races, file access and expiry, retry and two-parcel behavior, staff overrides, partner suspension, owner tracking and the existing Vendor and Custom Studio flows. Keep Cashfree configuration, new COD, Vendor activation and external logistics rollout under their respective approvals.

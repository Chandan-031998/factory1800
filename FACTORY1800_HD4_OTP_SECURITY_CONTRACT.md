# HD4 delivery OTP security contract

## Authorization and lifecycle

| Operation | Contract |
| --- | --- |
| List eligible parcels | `core_hd4_customer_parcels` returns eligible parcel IDs, tracking references and issuance cooldowns for the authenticated order owner. |
| Issue or replace a code | `core_hd4_issue` locks the owned order and checks the parcel, current accepted managed-rider assignment, canonical handover event, out-for-delivery state, operational eligibility and proof or exception state. It returns the code only in the issuance response. |
| Verify a code | `core_hd4_verify` requires a current enrolled, approved, active rider session with MFA. It locks the order, membership and assignment, then checks current eligibility and challenge lifetime. Successful code consumption creates the selected proof outcome in the same transaction. |
| Review | Existing MFA-protected warehouse review approves the current proof revision. OTP evidence is backed by a consumed challenge for that assignment and revision. A staff decision note is required. |
| Automatic transition | A private database-owner setting defaults to off. When enabled, a pending verification receipt authorizes one canonical shipment transition for the same rider, operation and parcel. The existing public fulfilment entry point remains staff-only. Mandatory photo proof prevents OTP-only automatic completion. |

The code is six decimal digits, including leading zeros. PostgreSQL's pgcrypto random source and rejection sampling produce a uniform six-digit value. A per-database secret protects the verification values with HMAC-SHA-256. The code itself is never written to challenge, attempt, audit, proof or tracking records. All challenge data, including verification values and the secret, lives behind RLS and revoked table grants. The rider and staff have no code retrieval endpoint. The customer's browser keeps the issued code in temporary component state.

## Limits and concurrency

- A code expires after ten minutes. Leaving the out-for-delivery milestone invalidates unused codes. Verification checks parcel, customer and assignment binding on every submission.
- Issuance is limited to one code per minute and four in a rolling hour per parcel. Replacement invalidates unused previous challenges and avoids reusing a parcel's prior codes.
- Five incorrect attempts lock a challenge. Ten incorrect attempts across replacements in an hour block further verification on that parcel for the remainder of the rolling window.
- A verification operation ID binds the actor, assignment and submitted value. Retrying the same operation returns its recorded outcome. A new operation cannot consume a used challenge.
- The order lock serializes competing issuance, verification and fulfilment actions. Consumption, proof, and any permitted automatic transition roll back together on error. The OTP flow has no payment, COD, refund, settlement-approval or inventory-write entry point.

## Future messaging integration

The disabled adapter is a trusted-backend interface. A future rollout must resolve the registered customer number from trusted order data and use server-held SmsHorizon secrets. Keep request and response bodies, provider message payloads, database bind values and DOM capture containing OTPs out of production observability and session replay. The current application records outcomes and operation IDs only. No messaging routes, jobs, provider endpoints, credentials or live sends were activated in HD4.

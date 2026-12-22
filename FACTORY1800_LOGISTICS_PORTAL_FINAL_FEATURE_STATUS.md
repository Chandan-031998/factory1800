# Factory1800 Logistics Partner Portal final feature status

**Implemented** means the module is connected in the local code. **Locally verified** means the isolated SQL fixtures exercised the contract. **Mocked** means the browser exercised the UI against fixture responses. **Not verified** and **Blocked** describe remaining LP5B work.

| Module | LP5A status | Evidence and remaining verification |
| --- | --- | --- |
| Authentication and registration | Implemented · Mocked | Sign-in, sign-out, signup, email callback, password recovery, protected deep links and failed callback feedback. Real SMTP, PKCE expiry and deployed redirects are not verified. |
| Partner approval and invitations | Implemented · Locally verified · Mocked | Admin review and invitation creation, verified-email binding, single-use acceptance, suspension and profile status. Hosted role and mail behavior are not verified. |
| Dashboard | Implemented · Locally verified · Mocked | Scoped counts, settlement totals and date filters. Hosted data scale is not verified. |
| Assigned shipments | Implemented · Locally verified · Mocked | Assignment projection, acceptance, decline, redacted history, stale assignment rejection and reassignment race. |
| Pickup management | Implemented · Locally verified · Mocked | Partner availability and acknowledgment, staff physical handover and exactly-once inventory commitment. |
| Active deliveries | Implemented · Locally verified · Mocked | Current assignment authorization and scoped routine milestones after verified handover. |
| Completed deliveries | Implemented · Locally verified | Historical shipments reuse the assigned shipment view. Delivered parcels and retained redacted history are separate from the active workflow. Hosted browser behavior is not verified. |
| Proof of delivery | Implemented · Locally verified · Mocked | Private evidence, pending staff verification, corrections and multi-parcel delivery. Live Storage and signed URL expiry are not verified. |
| Delivery exceptions | Implemented · Locally verified | Numbered reports, Admin review and approved reattempts. Hosted exception operation is not verified. |
| Return to origin | Implemented · Locally verified | Staff authorizes return. Partner records custody progress. Warehouse verifies receipt and inspects before disposition. |
| Returns and reverse pickup | Implemented · Locally verified | Assignment against approved return quantities, collection evidence, warehouse receipt and owner tracking. Hosted evidence transport is not verified. |
| Settlements | Implemented · Locally verified · Mocked | Same Admin ledger, linked forward and reverse lines, adjustments, approval, partial payment and outstanding balance. Real finance is not verified. |
| Transactions | Implemented · Locally verified · Mocked | Scoped recorded payments, method, masked references and duplicate prevention. |
| Reports and CSV exports | Implemented · Locally verified · Mocked | Filtered reports, date windows, verified outcome denominators, paginated CSV and formula protection. Production data scale is not verified. |
| Notifications | Implemented · Locally verified · Mocked | Deduplicated event identities, current-scope record links, unread counts and account-specific read state. |
| Profile and settings | Implemented · Locally verified · Mocked | Registration profile, verification documents and approved membership view. Real TOTP and live Storage are not verified. |
| Production release | Blocked pending LP5B | Canonical Seller baseline and hosted-ledger reconciliation, live Auth and Storage tests, DNS/TLS, hosting verification and operational approval remain pending. |

Support was an unrouted placeholder outside the LP1–LP4 business scope. The portal navigation now contains only implemented modules.

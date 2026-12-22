# Factory1800 Logistics Partner Portal LP5B staging checklist

LP5B requires a separately authorized isolated Supabase environment, test identities, synthetic orders and a controlled mail recipient. Keep production gates closed.

## Backend and host

- [ ] Obtain the canonical Seller baseline and compare the staging and release migration ledgers. Record the backup, Storage recovery point, restore rehearsal and rollback owner.
- [ ] Replay through 107 in isolation with the Seller prerequisite applied before 023 on a fresh target. Verify PostgREST signatures, grants, Auth, RLS, private Storage policies and the default-off logistics, Cashfree and COD state.
- [ ] Build the portal with the staging URL and publishable key. Verify its actual document root, direct refresh, protected deep links, 404s, certificate, HTTPS redirect, noindex header, static caching, browser console and Auth query handling.
- [ ] Confirm the compatible Admin and storefront versions against the same staging backend. Rehearse restoring the previous static artifact while preserving shared shipment and settlement data.

## Auth, access and evidence

- [ ] Use two distinct partner memberships, a suspended partner, an Admin, warehouse staff, finance staff and two independent buyers. Verify signup, invitation acceptance, MFA, callback allowlist, email verification and password-reset link expiry with controlled inboxes.
- [ ] Confirm unenrolled, suspended, cross-partner and AAL1 sessions cannot read operational records or mutate status. Verify an authorized Admin remains unable to use order permissions for finance unless the finance authorization also passes.
- [ ] Upload valid and invalid files to the private application and evidence buckets. Verify cross-partner Storage denial, signed URL expiry, revocation of new previews and the remaining lifetime of a previously issued link. Confirm historical parcels do not disclose recipient data.

## Operational acceptance

- [ ] Verify assignment, acceptance, warehouse handover, transit and staff-approved proof for a split order. Confirm canonical references, no duplicate stock commitment, and customer tracking updates for the correct buyer.
- [ ] Run a failed delivery, reattempt, return to origin and approved reverse pickup. Verify warehouse receipt and inspection, approved return quantities and redacted partner history.
- [ ] Reconcile forward and reverse charges, an adjustment, partial credits and the final settlement balance. Test a duplicate reference, an unauthorized finance write, masked reference rendering and a complete multi-page CSV export. Use recorded synthetic payments only unless finance gives separate authorization.
- [ ] Check concurrency at reassignment and proof review, notification deduplication, reminder timing, two users on one partner, and stale links after access is removed.
- [ ] Measure dashboard, report and export behavior against representative data volume and a mobile connection. Capture initial JavaScript transfer, filtered page latency and CSV export duration.

## Approval

- [ ] Record the staged artifact version and sign-off from operations, warehouse, finance and security. Confirm deployment order and restore ownership.
- [ ] Approve enrollment separately and define the disable procedure. Keep Cashfree configuration, new COD and Vendor activation under their respective approvals.

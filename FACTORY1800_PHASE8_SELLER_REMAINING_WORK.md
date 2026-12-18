# Phase 8B Seller remaining work

## P0 release/security blockers

- Reconcile/apply migrations 048–055 only in authorized isolated staging; do not repair production history from Seller Central.
- Verify RLS for all active direct browser table readers and ensure sensitive customer/bank/document fields are absent from Vendor projections.
- Provision/test private product media, verification, supplier-invoice and support-attachment buckets plus authorized signer/legacy functions.

## P1 Vendor implementation

- Add server-authorized related-record picker to support creation; validate selected operational record through its own scoped service.
- Implement and test Studio request and return-case focus, rather than relying on generic compatibility routes.
- Replace/reconcile legacy direct onboarding writes with the authoritative Phase 4 contract where required.
- Add fixture/browser tests for support upload retry, signer expiry, pagination, refresh/stale response, non-approved membership and related links.

## P2 usability/reporting

- Add genuine browser responsive coverage; current tests primarily validate helpers/route text.
- Reconcile dashboard finance summaries against Phase 6 list projections to avoid legacy-table double counting.

## Business decisions

- Supplier invoice issuance authority (VEN-039), partial payments/reversals, commission provenance, Studio payment/supporting-function operating model.

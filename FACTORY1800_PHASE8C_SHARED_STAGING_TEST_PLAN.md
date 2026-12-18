# Phase 8C shared staging test plan

1. Reconcile migration history; apply 056 and provision the restricted bank Vault key; deploy/verify the verification signer.
2. Test approved, pending, under-review, rejected, suspended, missing-membership and unauthenticated personas across onboarding, documents, support and operational routes.
3. Validate two Vendor tenants, foreign IDs, signed URL expiry, documents, bank replacement/revision conflict, onboarding submit conflict, fulfilment cursors, returns and dashboard range boundaries.
4. Apply 058 and validate dashboard exact paise totals, >25 rows, Asia/Kolkata boundaries and unknown historical confirmations.
5. Compare direct notification/onboarding/settlement/assignment queries against the supplied 057 SQL. Replace or explicitly retain each grant.
6. Only then apply 057 as a separate coordinated cutover; re-run browser smoke tests and verify no legacy direct denied calls occur.

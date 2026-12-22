# Factory1800 Logistics Partner Portal LP5 acceptance plan

1. Establish an isolated staging environment with the Supabase Auth, Storage and Seller prerequisites. Replay migrations through 107 before testing. Keep production gates closed.
2. Verify registration, password reset delivery from the configured SMTP sender, callback allowlists and TOTP. Use two separate partner memberships and separate warehouse, Admin, finance and shopper identities.
3. Walk a split order through dispatch, partner acceptance, private proof review, delivery and customer tracking. Verify uploads, content limits, signed-preview expiry and account revocation in real Storage.
4. Verify a failed attempt, staff reattempt, return to origin, approved reverse pickup and warehouse inspection. Reconcile stock and confirm partner isolation after reassignment or suspension.
5. Reconcile a forward and reverse statement, signed adjustment, partial payment and final balance against the existing finance ledger. Check historical reference masking, cross-partner isolation and multi-page CSV output.
6. Check in-app notifications for source deduplication, concurrent actions, reminder timing, same-partner accounts and revoked deep links. Exercise mobile use and high-volume date ranges.
7. Record warehouse, finance and security sign-off and define the authorized enrollment rollout and disable procedure. Keep Cashfree, new COD and any external notification or payment provider under separate approval.

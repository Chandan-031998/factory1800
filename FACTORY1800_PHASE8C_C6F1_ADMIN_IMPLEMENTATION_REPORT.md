# Factory1800 Phase 8C-C6F.1 rejected-Vendor profile correction

Implemented and verified locally in the Admin repository. [Migration 059](supabase/migrations/202612180059_vendor_rejected_profile_correction.sql) allows authenticated members of a rejected Vendor to correct that Vendor's existing onboarding profile fields. The account creator submits the corrected application through the existing onboarding RPC.

## Defect and correction

The inherited permissive UPDATE policies `members update their draft` and `vendor members or creator update draft` allow an eligible rejected row in their `USING` clauses. Both permissive `WITH CHECK` clauses accept only `draft` or `pending_verification` as the resulting status. The restrictive 057 UPDATE policy includes rejected, but cannot supply the permissive check that the resulting row needs. In the pre-059 disposable baseline, the owning user's onboarding status returned `can_edit: true` and the profile PATCH raised SQLSTATE `42501`.

059 adds one authenticated permissive UPDATE policy with matching `status='rejected' AND is_vendor_member(id)` conditions before and after the update. This works alongside 057's existing restrictive policy, SELECT scope, and column-level UPDATE allowlist. The migration checks for the 057 restrictive rule, enabled RLS and absence of effective UPDATE grants outside the 057 allowlist. A pre-057 disposable clone rejected 059 before creating the policy.

The existing `vendor_onboarding_status(target uuid)` keeps its response and authorization. For a rejected account, `can_edit` now reflects actual membership. Draft/pending behavior is preserved. There is no new browser grant or profile RPC. No historical migrations or Admin UI files changed. The [Seller onboarding contract](FACTORY1800_PHASE8C_C6F1_SELLER_ONBOARDING_CONTRACT.md) gives the exact read/write projection and examples.

## Workflow and Admin verification

- **Authorized correction.** The isolated SQL fixture registers a draft, adds the owning membership and submits through `vendor_submit_onboarding`. An independent AAL2 Admin starts review, rejects the original document and rejects the application with reasons. An authenticated member can save an allowed field and the owner can correct the business and store names. A different Vendor, a suspended account and a rejected creator without membership cannot edit. Review, status, completion and owner fields remain protected. Direct wildcard profile, bank ciphertext and document path reads stay denied.
- **Readiness and resubmission.** The old rejection reasons remain in profile and audit history. The existing document-registration command links the new private evidence to its previous version. Readiness blocks incomplete resubmission, then permits it once the replacement is registered. Stale profile revisions still produce `40001` on submission. An exact retry returns the stored response and adds no duplicate submission event. A different payload with that operation ID is denied. Owning staff can correct permitted fields while the account creator alone can submit.
- **Admin review.** The same `admin_vendor_list(review_queue=>true)` and `admin_vendor_profile` RPCs used by the Admin pages return the resubmitted account, corrected profile, rejection event, retained original and pending replacement. The service-only verification locator resolves the replacement for an independent AAL2 Admin and denies an AAL1 Admin. Admin approval is blocked until the replacement is verified, then the existing approval command succeeds. The Vendor receives approved operational access only after approval. Approved core profile fields remain read-only.

[Pending Approvals UI](src/pages/admin/vendors/VendorDirectory.tsx) · [Vendor profile and evidence UI](src/pages/admin/vendors/VendorProfile.tsx) · [Dedicated SQL regression](supabase/tests/vendor_rejected_profile_correction.test.sql)

## Actual validation

- The pre-059 disposable fixture reproduced the rejected-account UPDATE denial. A separate pre-057 disposable clone confirmed that 059 refuses the unsafe migration order.
- All **20 SQL regression files** passed against a disposable post-059 clone. The dedicated suite reported **15 named workflow checks**, with additional authorization and conflict assertions. The disposable database includes reconstructed inherited Seller policies, so canonical shared staging still needs verification.
- All **12 Admin Chromium fixture tests** passed for approvals, role/MFA guards and private evidence preview/download. The tests intercept Auth and file requests. Real cross-portal delivery and signed file bytes remain part of staging acceptance.
- Production build, lint, **32 Vitest tests**, and `git diff --check` passed. Vite emitted the existing bundle-size advisory.

## Windows C6G handover

Changed files include the migration, the dedicated SQL regression, both C6F.1 reports, the [Seller cutover contract](FACTORY1800_PHASE8C_C6F_SELLER_CUTOVER_CONTRACT.md), the [dependency matrix](FACTORY1800_PHASE8C_C6F_DEPENDENCY_MATRIX.md) and the [integration guide](VENDOR_INTEGRATION.md).

Stage 057 before 059 with the existing 052 onboarding and 056 evidence contracts available. Use a compatible Windows profile projection and allowlisted PATCH, then refetch readiness and submit with the existing creator-only RPC. Retain the separate coordinated security cutover and verify actual Seller/Admin identities and signers before shared release. All work was local. The Windows repository and the hosted database, migration history, data and function deployments were left unchanged.

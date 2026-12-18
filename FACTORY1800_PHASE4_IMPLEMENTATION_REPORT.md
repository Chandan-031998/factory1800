# Factory1800 Phase 4 implementation report

Phase 4 covers VEN-018–020 and the applicable onboarding, account review and document workflows in VEN-003–008. The Admin application and additive shared migration are implemented in this checkout. The Seller Central Windows implementation and a hosted cross-portal run are release dependencies.

## Delivered workflows

| Audit items | Delivery |
| --- | --- |
| VEN-018 | Approved suppliers can request additional exact categories with private draft identity, optional supporting evidence, server-backed listing and a shared Vendor submission contract. The Admin queue uses authorized counts, filters and pagination. |
| VEN-019 | Independent AAL2 review, inherited evidence rules, live approval blockers, secure document review and atomic approval via `vendor_categories`. The Admin detail includes prior versions, existing grants and decision history. |
| VEN-020 | Corrections, versioned resubmission, reasoned rejection, linked reapplication, optimistic concurrency, idempotent decisions and deep-linked inbox notifications. |
| VEN-003–004 | Safe owner readiness and submission RPCs, meaningful Admin blockers, and retained initial category selection, correction and attestation paths. |
| VEN-005 | Existing rejection, suspension and reactivation controls plus member-scoped status, remarks and permitted next actions. Restricted workflows stay blocked while suspended. |
| VEN-006–008 | Existing directory and secured Vendor profile with document scope, permitted metadata, validity, prior review notes and replacement chain. Document queue links to Vendor review and can sign authorized previews and downloads. |

## Main changes

| Area | Files |
| --- | --- |
| Admin routes and screens | [App.tsx](src/App.tsx), [VendorCategoryRequests.tsx](src/pages/admin/vendors/VendorCategoryRequests.tsx), [VendorCategoryRequest.tsx](src/pages/admin/vendors/VendorCategoryRequest.tsx), [VendorDocuments.tsx](src/pages/admin/vendors/VendorDocuments.tsx), [VendorProfile.tsx](src/pages/admin/vendors/VendorProfile.tsx) |
| RPC typing and display | [vendorVerification.ts](src/services/vendorVerification.ts), [vendorAdmin.ts](src/services/vendorAdmin.ts), [database.types.ts](src/types/database.types.ts), [format.ts](src/pages/admin/vendors/format.ts) |
| Shared database | [202612180052_vendor_category_expansion.sql](supabase/migrations/202612180052_vendor_category_expansion.sql) |
| Verification | [vendor_category_expansion.test.sql](supabase/tests/vendor_category_expansion.test.sql), [vendor-verification.spec.ts](e2e/vendor-verification.spec.ts), [vendor-admin.spec.ts](e2e/vendor-admin.spec.ts), [format.test.ts](src/pages/admin/vendors/format.test.ts) |
| Handover | [Phase 4 Vendor contract](FACTORY1800_PHASE4_VENDOR_CONTRACT.md), [Vendor integration](VENDOR_INTEGRATION.md) |

## Backend audit and compatibility

- The existing account states are `draft`, `pending_verification`, `under_review`, `approved`, `rejected` and `suspended`. Admin corrections reset to draft. Existing category review tracks pending or approved via `approved_at` and records corrections separately. The earlier dated review RPC has no terminal category rejection or immutable submission versions.
- The Seller baseline permits creation of its own draft and owner membership. Member and creator policies cover allowed profile access and draft workflow updates. Addresses, agreement inserts, bank details, document rows and initial category rows use vendor membership plus server guards. The earlier triggers protect review fields, ownership, agreement acceptance and reviewed evidence. Operational restrictions in 047 are reused. Phase 4 blocks new direct category links for previously approved accounts while preserving pending and approved legacy rows.
- Migrations 023–029 provide the existing AAL2 Admin review, category requirement inheritance, dated document review and private verification Storage authorization. `admin_review_vendor`, `admin_vendor_category_verification`, `admin_review_vendor_evidence_dated`, `admin_vendor_document_location` and `admin_vendor_profile` retain their signatures. Legacy review remains at `/admin/vendors/categories/legacy` for onboarding and prior pending links. Any category with an explicit expansion follows its request review path. Admin document review reuses the dated evidence RPC and existing private signing path.
- Migration 052 adds five RLS-enabled request, version, evidence, event and replay tables, a reference sequence, constraints and indexes. It adds nullable document scope, replacement and registration identity fields. It preserves approved links and snapshots, and requires exact active taxonomy plus authorized current evidence for new approval. It reuses the existing dataset, assignment and quotation eligibility code.
- The migration does not reset onboarding, request new bank account numbers, migrate existing objects or revise unrelated finance and order flows. New document metadata is optional for older rows. Authorized viewers can still access available legacy files through the existing private bucket. Pre-052 replacement records may have no explicit linked predecessor. Document review remains an Admin evidence check with attestation, while Storage/API validation checks metadata and object scope.
- Category approval evaluates current evidence at decision time. Later evidence expiry is surfaced for renewal and future checks. The existing exact eligibility grant remains in force under the prior operational rules.
- The Category Requests queue treats submitted and resubmitted as pending and approved and rejected as historical. Live readiness is reported separately from immutable version checklists. Dates use Asia/Kolkata. This workspace shows reviewer UUIDs returned by the authorized projection.

## Verification

| Check | Result |
| --- | --- |
| Build | Passed TypeScript, Vite and sitemap generation. Vite emitted the existing large-bundle advisory. |
| Lint and diff | Passed `npm run lint` and `git diff --check`. |
| Unit | **25 passed across nine files**, including four new document display and pagination tests. |
| Browser | **26 Chromium fixture tests passed** across verification, Admin review and navigation, datasets, assignment and commercial quotations. Three Phase 4 scenarios cover filtering and correction, mobile verification and approval, and private preview, download and replacement navigation. Browser Storage and Auth endpoints are intercepted fixtures. |
| Phase 4 SQL | **27 reported lifecycle checks** passed against disposable PostgreSQL with modeled Seller baseline. This includes onboarding, cross-tenant and AAL2 denials, expiry, versioning and replacement, notifications, onboarding and account state, and actual writes through Phase 1 dataset and Phase 2 assignment operations and Phase 3 product eligibility projection. |
| Concurrent decisions | **2 race assertions passed** in an isolated two-session run. The second session waits for the first decision. It returns a stale-revision denial after the first commits one decision and one notification. The normal SQL fixture rolls back and this optional race commits only in its dedicated disposable clone. |
| Adjacent SQL suites | **89 reported assertions** passed across Admin verification (10), legacy category verification (7), datasets (7), catalogue/source and supplier (11), commercial quotations (9), and catalogue vendor operations (45). Product media compatibility passed six silent assertions. |
| LAN | Dashboard, approvals, categories and documents each returned HTTP 200 on `192.168.29.192:5173`. Admin reads and decisions still require an authorized session and a migrated backend. |

Normal SQL execution uses `psql -X -v ON_ERROR_STOP=1 -f supabase/tests/vendor_category_expansion.test.sql` on a disposable shared schema. To repeat concurrent review, use a new disposable clone on a Unix socket and run with `-v expansion_race=1`. The old Admin verification tests use pgTAP.

## Linked state and outstanding staging work

The linked database was inspected read-only. Migration history matched through 047 and lacks 048 through 051. The linked schema contains Phase 1 dataset history, the Phase 2 catalogue source relation, and the Phase 3 commercial quotation table and command RPC. The Phase 4 request table is absent. The read-only inventory confirmed RLS is enabled on all eleven requested relations and verified the five existing Admin RPC signatures. Object existence establishes partial schema presence and does not establish migration equivalence. The configured verification bucket is private with a 10 MiB limit and PDF, JPEG, PNG and WebP MIME restrictions. The dedicated product media setting is unset. Phase 4 was verified on disposable PostgreSQL and is pending application to a verified shared staging baseline.

For release, reconcile 048–051 against the actual object definitions and release ledger with the migration owner, then validate 051 and 052 on canonical isolated staging. Confirm the dedicated product media configuration and the cross-portal Phase 1–3 regressions there. Verify actual hosted Storage preview, download and expiry with authorized and denied sessions. The existing development frontend can render the updated routes. Phase 4 request and document queue data require an environment with 052. The Windows Seller repo, linked deployment and migration history were left untouched.

The cross-portal gap matrix and Phase 3 Seller implementation report named in the request were absent from this checkout. The audit used the Admin functional audit, action matrix, shared schema contract, Phase 3 Admin contract/report, current integration documentation, defining migrations and linked catalog metadata.

## Required Windows Seller work

By the [Phase 4 contract](FACTORY1800_PHASE4_VENDOR_CONTRACT.md), regenerate database types from shared staging and implement the Seller category request list/detail, private draft and evidence editor, submit/correct/resubmit/reapply flow, document registration and replacement history, and onboarding readiness and submission. Drive actions from server state and preserve idempotency keys for retries. Resolve the category, document and onboarding inbox links with normal tenant checks. Validate the cross-portal acceptance checklist against the shared staging baseline before release.

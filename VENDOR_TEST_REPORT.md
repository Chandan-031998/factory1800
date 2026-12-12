# Factory1800 vendor integration test report

## Results

| Check | Result |
| --- | --- |
| TypeScript | Passed with `npm run typecheck`. |
| ESLint | Passed with `npm run lint`. |
| Existing unit tests | 8 passed in 3 test files. |
| Playwright | 31 passed, including 6 vendor admin tests. The 12 existing credentialed mutation tests were skipped because an authorised isolated test environment was unavailable. |
| Isolated PostgreSQL compatibility and RLS | 13 scenarios passed in PGlite using a temporary fixture built from the linked table shapes, constraints and relevant policies. The fixture contained synthetic users, vendors and objects. |
| Production build | Passed with Vite's existing large-chunk warning. |
| Live schema inspection | Read-only catalogue, RLS policy, constraint and aggregate queries confirmed the Seller Central schema and the incomplete pending registration. |

The browser tests cover sidebar section order, collapsed mode, persistent footer controls, active routes, document access and approval through mocked signed Storage and review RPCs, incomplete-onboarding corrections, non-admin access, and mobile and tablet sizing. The public accessibility sweep found a loading-state ARIA issue on the homepage. Adding the appropriate status role cleared that test. The public route sweep emitted a React render-depth warning while its assertions passed.

The isolated SQL checks covered anonymous and seller admin denial, admin MFA, cross-vendor privacy, protected review fields, blocked incomplete approval, notification and audit writes, signed-object authorisation, seller status and stock enforcement, real private media checks for product approval, support reply author attribution, category attribute visibility and nonnegative inventory adjustments. The durable pgTAP smoke test is in `supabase/tests/vendor_admin_verification.test.sql`. The native Supabase pgTAP suite requires a running Supabase test stack with the original Seller Central schema and reviewed migrations; execution here used an isolated PostgreSQL runtime.

## Files and database changes

- `src/App.tsx`, `src/components/admin/AdminLayout.tsx` and `src/components/admin/VendorNavigation.tsx` connect the existing shell to the vendor routes and sidebar. `src/pages/admin/AdminOverview.tsx` adds the compact widget. `src/styles/admin.css` uses the existing admin theme.
- `src/pages/admin/vendors/` contains the overview, directory, profile, review, operational views, support, settings and attribute editor. `src/pages/admin/AdminCatalog.tsx` embeds category vendor requirements and attributes.
- `src/services/vendorAdmin.ts`, `src/services/adminData.ts` and `src/types/database.types.ts` contain the typed browser data integrations and admin notification queries.
- `src/pages/Home.tsx` fixes homepage loading status semantics.
- `supabase/migrations/202612110023_vendor_admin_verification.sql` through `202612110027_vendor_category_attributes.sql` contain the SQL changes for review. They reuse `vendors`, `vendor_users`, existing onboarding, catalogue and operations relations, `vendor_notifications`, `notifications`, `audit_logs` and `website_settings`. Review the exact mapping and deployment prerequisites in the integration and database mapping documents.
- `e2e/vendor-admin.spec.ts` and `supabase/tests/vendor_admin_verification.test.sql` cover the core browser and backend permissions paths.

## Release blockers

The live pending vendor records only an onboarding completion flag. The linked database has no addresses, verification documents, category selections, bank records or agreement acceptance for that submission. No dedicated Vendor Storage bucket was present. The account needs a correction request and Seller Central resubmission before a successful approval.

A credentialed Seller Central checkout and isolated Supabase environment are still required to test live registration, document uploads, correction resubmission, portal status refresh, product publication, multi-vendor checkout, fulfilment and settlements. Purchase orders and the newer operations mutations described in the integration guide remain outstanding. The changes are local and the production database was accessed only for read-only inspection.

## Migration 028 follow-up

| Check | Local result |
| --- | --- |
| TypeScript and ESLint | Passed. |
| Unit tests | 8 passed. |
| Chromium browser tests | 13 passed on a synthetic Supabase host. The suite covered the vendor admin and Custom Studio fixtures, including category correction and blocked approvals at 390 px and 1440 px. |
| Database and permission checks | 20 scenarios passed against a disposable PGlite PostgreSQL fixture. Seven scenarios ran from `supabase/tests/vendor_category_verification.test.sql`, and 13 regression scenarios covered the existing workflow. The post-028 SQL verification passed against the same isolated schema. |
| Production build | Passed with Vite's large-chunk warning. |

Database tests covered complete and incomplete onboarding, correction and resubmission, missing and unverified certificates, recording expiry, expired evidence, inherited requirements, direct-write and non-admin denial, cross-vendor document and Storage access, anonymous Storage denial, and preservation of existing category approvals.

### Changed files for migration 028

- `supabase/migrations/202612110028_vendor_category_verification.sql` adds evidence gates, expiry checks, correction notifications and private Storage policies.
- `supabase/tests/vendor_category_verification.test.sql` adds isolated SQL permission and workflow coverage. `supabase/vendor-rollout/03_verify_category_verification.sql` checks the resulting grants, triggers and policies.
- `src/pages/admin/vendors/VendorCategoryReview.tsx` and `VendorProfile.tsx` show the review state and wire category and document actions. `src/pages/admin/AdminCatalog.tsx` adds expiry-required document types. `src/styles/admin.css` styles the review using the admin theme.
- `src/services/vendorAdmin.ts`, `src/services/adminData.ts`, `src/types/database.types.ts` and `e2e/vendor-admin.spec.ts` connect and test the new interfaces.
- `VENDOR_SELLER_CENTRAL_SETUP.md`, `VENDOR_ADMIN_INTEGRATION.md`, `VENDOR_APPROVAL_WORKFLOW.md` and `VENDOR_MIGRATION_EXECUTION_CHECKLIST.md` document the rollout, manual history repair and remaining integration work.

Live Seller Central and live Storage API signing and expiry remain to be verified. Public product media publication remains a separate trusted operation. The browser suite used mocks and the database tests used disposable fixtures. The production project received no writes.

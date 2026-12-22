# Factory1800 LP3 test results

## Local database and application checks

- Migration replay passed through 106 on disposable PostgreSQL with synthetic Supabase Auth, Storage and Seller prerequisites. Migrations 001–105 were preserved.
- The combined manual delivery, LP2 and LP3 SQL suite reported 148 assertions. The LP3 cases covered private and invalid uploads, cross-partner restrictions, proof rejection and replacement, repeat submission, split-order delivery, protected custody transitions, reattempts, RTO, reverse collection, verified warehouse receipt, staff inspection, order-owner tracking, and suspended or superseded assignments.
- The two-session LP3 concurrency case verified that partner reporting waits on a staff approval in progress and that the competing report is rejected after the parcel is delivered.
- Regression suites passed for LP1, Phases 2A–2C, synthetic Cashfree, catalog inventory concurrency, Vendor security and Custom Studio Phases 2–5.
- Lint, TypeScript and production builds passed in both repositories. The storefront passed 37 unit tests and the offline SEO audit checked 47 routes with zero issues. Build notices included chunk size and React Router module directives.

## Mocked browser verification

- Partner Portal passed seven Chromium tests, including private proof upload and the pending staff review on mobile.
- Admin and storefront passed 118 Chromium tests. Twelve credentialed tests were skipped. Coverage included private preview, proof approval, buyer return tracking, existing Vendor and Custom Studio workflows, and staff-only manual delivery.

## Staging verification pending

SQL tests exercised Storage policies using local fixtures and the browser tests mocked Auth, Storage and RPC transport. Actual Supabase upload and signed URL expiry, hosted SMTP, credentialed operations and live payment traffic remain outside local verification. External partner access and production payment configuration were not changed.

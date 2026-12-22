# Factory1800 LP4 test results

## Local verification

- Replayed migrations through 107 on disposable PostgreSQL over a Unix socket using synthetic Supabase Auth, Storage and Seller prerequisites. Migrations 001–106 were preserved.
- The combined LP2–LP4 and manual fulfilment SQL suite passed 184 reported assertions. LP4 coverage included draft and approved amounts, forward and reverse charge linkage, signed adjustments, partial and final payment, duplicate reference prevention, masked payment references, date filters, pagination, dashboard figures, notification deduplication, separate read state for two accounts at one partner, and access revocation.
- The independent LP1, Phases 2A–2C, synthetic Cashfree, inventory concurrency, Vendor security and Custom Studio Phases 2–5 SQL regressions passed.
- Lint, TypeScript and production builds passed in both repositories. Admin and storefront passed 37 unit tests and the offline SEO audit checked 47 routes without issues. The partner portal passed two unit tests for CSV formula handling and exporting every page of a filtered result.
- Vite reported its existing bundle-size warnings. The portal also reported React Router module-directive notices.

## Mocked browser tests

- The Logistics Partner Portal passed eight Chromium tests. LP4 exercised the dashboard date filter, scoped statement opened from a notification, unread updates and a CSV export spanning multiple pages.
- Admin and storefront passed 119 Chromium tests. Twelve credentialed tests were skipped. Coverage included payment-method recording in the existing ledger, owner tracking, and the existing Admin, Vendor and Custom Studio flows.

## Pending LP5 staging verification

Real Supabase Auth, PostgREST and Storage transport, sustained data volume, production notification timing and credentialed journeys require an isolated staging project. This phase used synthetic payment records and mocked browser services. It made no production payment, bank transfer, credential, hosted configuration or rollout changes.

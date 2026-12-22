# Factory1800 LP2 test results

## Local PostgreSQL and application builds

| Check | Result |
| --- | --- |
| Migration replay | Replayed repository migrations through 105 on disposable PostgreSQL over a Unix socket. Used the local synthetic Supabase Auth, Storage and Seller baseline. |
| LP2 and manual delivery | Passed with 111 reported assertions. Covered default-off gate, MFA, partner isolation, reassigning and cancelling stale assignments, suspension, version conflicts and retries, collection acknowledgement, warehouse evidence, stock commitment, tracking attribution, redaction and multi-parcel dispatch. |
| Concurrent acceptance and reassignment | Passed with two local database sessions. Old partner acceptance waited on the order lock and was rejected after Admin committed the reassignment. |
| Existing SQL regressions | LP1, Phases 2A–2C, synthetic Cashfree, catalog inventory concurrency, Vendor security and Custom Studio Phases 2–5 passed in separate disposable databases. |
| Admin and customer application | Lint, TypeScript, production bundle, offline sitemap and SEO audit passed. The unit suite passed all 37 tests across 14 files. |
| Logistics Partner Portal | Lint, TypeScript and production bundle passed. The production bundle reported the Vite chunk-size warning and React Router module-directive notices. The Admin and customer bundle also reported a chunk-size warning. |

## Mocked Chromium

| Workspace | Result |
| --- | --- |
| Admin and customer | 117 passed. Twelve credentialed tests were skipped. Coverage included the Admin queue at mobile and desktop widths, assignment and manual handover, attribution on both customer tracking views, Vendor and Custom Studio. |
| Logistics Partner Portal | Six passed with mocked Auth and RPC responses. Covered reset email request and callback, signup and sign-in, disabled operational access, mobile shipment search, acceptance, collection and routine milestones. |

## Unverified

- The two apps were checked against fixtures. Hosted Supabase PostgREST, production RLS, real partner sessions and live shipment events require the LP1 staging and security review.
- This run used synthetic Cashfree confirmation data. It did not verify real payment processing, SMTP delivery or hosted password-reset redirects.
- Final delivery evidence and partner exception or reverse-pickup actions remain LP3 work. Production payments, new COD, Vendor activation and external partner access were not enabled by these tests.

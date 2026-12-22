# Factory1800 logistics test results

The SQL cases use disposable PostgreSQL and synthetic Auth, Storage, Seller and Cashfree data. Browser coverage uses local Chromium and fixture endpoints. No real bank payment, courier booking, payment provider operation or production deployment was part of these checks.

| Coverage | Evidence |
| --- | --- |
| Existing commerce | Phase 2A, 2B and 2C, Cashfree, stock concurrency and manual delivery SQL suites. |
| Vendor and Studio | Vendor security and Custom Studio phases 2–5 SQL regressions, plus existing Chromium fixture suites. |
| Coverage and checkout | Mysuru local coverage, Bengaluru intercity rejection and authorized courier acceptance, multiple partner suggestions, unsupported PIN, inactive partner, weighted PIN pricing in accepted checkout terms. |
| Parcels and tracking | Multiple parcel handovers, duplicate handover and tracking reference safeguards, manual courier booking attached to the same parcel, delayed/failed states, owner-only tracking and a public timeline without internal costs or notes. |
| Returns and settlements | Reverse pickup, warehouse inspection/disposition, verified stock behavior, reverse-only settlement, duplicate line prevention, partial payments, duplicate payment references and authority checks. |
| Private data | Scoped RPCs reject buyer, AAL1 and unauthorized staff access. Warehouse staff cannot open partner documents. Genuine signed downloads and untrusted upload integration are staging checks. |

## Results

- PASS. Fresh replay of all 103 tracked SQL migrations on disposable PostgreSQL with synthetic Auth, Storage and Seller prerequisites.
- PASS. 285 assertions across Phase 2A (38), Phase 2B (81), Phase 2C (50), Cashfree SQL (46), and integrated manual logistics (70). Stock concurrency, Vendor security and Custom Studio phases 2–5 passed separately.
- PASS. 116 fixture Chromium tests passed and 12 credentialed tests skipped in the full browser run. The final follow-up passed all 18 affected logistics, fulfilment and storefront tests, including the 390px and 1440px operations queue.
- PASS. ESLint, TypeScript, 37 Vitest tests and six Cashfree Deno adapter tests. Production compilation and offline SEO passed with 47 routes checked and zero SEO issues. Vite continues to report its entry-chunk size advisory.
- STAGING. Exercise real Supabase authentication, private signed file transport, scanner and printer workflows, approved merchant sandbox reconciliation, and external partner operating tests. Retain fixture records and resulting screenshots for that review.

# Factory1800 manual delivery acceptance

Testing used synthetic records and disposable PostgreSQL, mocked Supabase in Chromium, and mocked Cashfree. No live provider calls or hosted project changes were made.

| Check | Evidence |
| --- | --- |
| Migration replay | Complete local replay of 001–096. The manual delivery SQL suite reported 38 passing assertions and exercised competing handover requests through two PostgreSQL connections. |
| Cashfree SQL | All 41 Cashfree assertions passed on the final schema with the local delivery partner workflow, including capture expiry races, inspected returns, refund caps and verified completion. |
| Other SQL regression | The Phase 2C storefront, Vendor catalogue operations, catalogue/source and supplier, Studio Phase 2–5 and configured Studio pricing passed on the final schema. Phase 2A, Phase 2B and the original COD-dependent inventory concurrency suite passed on the pre-cutover template through 091. |
| Browser | 35 mocked Chromium cases cover partner management, parcel assignment and handover, both customer tracking views, unsupported checkout, Cashfree and COD regressions, account flows, Vendor assignment and Studio. |
| Static and unit | ESLint and TypeScript passed. Vitest reported 37 passing tests. Six mocked Cashfree adapter and webhook tests passed, and both Cashfree Edge entry points passed Deno type-checking. |
| Build and offline SEO | Production-mode Vite compilation passed. Offline SEO generated 19 indexable URLs and 30 public snapshots. The build emitted a bundle-size advisory. Active source, Edge configuration and compiled assets contain no retired provider runtime references or private credential identifiers. |
| Real environment | Hosted Supabase acceptance, approved Cashfree sandbox testing, and physical delivery partner operations remain pending. The hosted historical booking count is unverified. |

## Requested scenarios

| Scenario | Result and evidence |
| --- | --- |
| 1. Cashfree checkout and payment | Mocked payment return and authenticated webhook. Disposable PostgreSQL advances the correct paid order. |
| 2. Verified order appears in Admin | SQL Admin projection and mocked order workspace show paid packed orders. |
| 3. Unpaid orders | SQL rejects preparation and retains existing Cashfree dispatch checks. |
| 4. Admin creates city partner | SQL creates a partner with two PINs and filters by PIN. Chromium exercises the settings form. |
| 5. Destination-specific assignment | SQL rejects a partner from another city and confirms exact matching assignment. |
| 6. Unsupported checkout | SQL rejects order creation for an unsupported city. Chromium keeps payment initiation disabled for an unsupported PIN. |
| 7. Manual preparation and packing | Existing pick, inspection and packing operations create exact parcel quantities. |
| 8–9. Dispatch, handover and inventory | Two concurrent handover requests return the same result. PostgreSQL confirms one sale movement, with the second parcel still reserved. |
| 10–11. Tracking and separate parcels | SQL verifies separate references and latest buyer-facing messages. Chromium verifies distinct parcels in both tracking views at 320px and 1440px. |
| 12. Partner deactivation | SQL confirms new coverage stops and existing parcel snapshots stay on the order. |
| 13. Manual cancellation and returns | SQL records local reverse pickup with an internal reference and verifies physical receipt before restocking. Ordinary eligible Cashfree cancellation completes through the refund workflow. Historical booking holds continue to guard cancellation and replacement. |
| 14. Cashfree refund regression | Final-schema Cashfree suite verifies full and partial refunds, request replay, cap concurrency and financial reports. |
| 15. Authorization and privacy | SQL rejects foreign order reads, direct private table access, customer shipment writes and settings changes without MFA. |
| 16. Vendor and Studio | SQL and browser regressions pass. |
| 17. Retired runtime | SQL verifies revoked access and inactive provider configuration. Scoped source and bundle scans find no active provider adapter, client, callback or deployment configuration. |

# Cashfree Phase 3 acceptance

## Evidence classification

| Class | Evidence |
| --- | --- |
| Unit | ESLint and TypeScript passed. Vitest passed 38 tests across 14 files. |
| Mocked provider | All five Deno tests passed for configuration, create-order idempotency and timeout recovery, refund status polling, authenticated raw webhook bytes and settlement summary loading. A sixth Deno test ran the webhook entry point with mocked Cashfree and Supabase requests, covering invalid signature, delayed evidence and replay. Both Edge entry points passed `deno check`. |
| Disposable database | Replayed migrations 001–086 against a local PostgreSQL instance with the repository’s auth and storage test scaffolding. The Cashfree suite reported 41 successful assertions. Phase 2A, Phase 2B, Phase 2C, Vendor operations and stock concurrency, source and supplier, Custom Studio 2–5, and configured Studio price suites passed on isolated databases. |
| Mocked browser | All 30 Chromium tests passed. The fixtures checked mobile checkout and returns, session retry and reload, backend-confirmed status, COD, Phase 2B and 2C, Vendor assignment, and Studio customer, admin and vendor fixtures. |
| Compilation and SEO | Production Vite build and offline SEO generation passed using inert Supabase browser configuration. Generated 19 indexable URLs and 30 public snapshots. The build emitted a bundle-size advisory. The generated UI assets contained no Cashfree server credential variable names or provider client-secret headers. |
| Actual Cashfree sandbox | **Blocked.** Authorized credentials, staging domain and explicit permission for external synthetic transactions are required. |
| Authorized Supabase staging | **Blocked.** An isolated hosted project and explicit authorization are required. |
| Not verified | Live callback delivery, live provider expiry and termination, actual SDK redirects, actual refund timing, merchant settlement entitlement and per-order settlement reconciliation. |

## Mandatory scenarios

| # | Scenario | Local evidence |
| ---: | --- | --- |
| 1 | Successful online checkout | Mocked Chromium and disposable database create an online intent and confirm the capture. |
| 2 | Exact provider amount and currency | Mocked provider validates JSON amount and currency. SQL compares the accepted quote with the committed order. |
| 3 | Repeated checkout | The same SQL request key returns the existing order. The adapter GET reuses its merchant order. |
| 4 | Create timeout after provider commit | Mocked POST loses its response. GET recovers the same reference. |
| 5 | Successful signed webhook | Mocked Edge entry point accepts the signed webhook after verified provider evidence. Disposable SQL covers durable registration and capture. |
| 6 | Invalid webhook signature | Mocked invalid signature, byte changes, invalid delivery version and out-of-window timestamp. |
| 7 | Duplicate webhook | The delivery is recognized as processed and payment replay creates one receipt. |
| 8 | Out-of-order events | A late failure leaves a verified capture intact. |
| 9 | Multiple attempts | Failed, pending and captured attempts are retained individually. |
| 10 | Failed payment | The mobile return screen shows the failed attempt and a retry action. |
| 11 | Pending payment | Pending attempts keep stock reserved through an attempted expiry. |
| 12 | Closed checkout | The browser fixture closes its mocked hosted session and reloads the return page. The intent remains available. |
| 13 | Customer retry | The mocked SDK opens the matching session and existing order. |
| 14 | Wrong amount | The mismatched capture enters the finance queue. |
| 15 | Wrong currency | The currency mismatch enters the queue and stays out of INR ledger totals. |
| 16 | Foreign access | Another authenticated buyer receives no payment projection. |
| 17 | Expired intent | An unpaid order closes only on conclusive provider evidence in the SQL fixture. |
| 18 | One release | Expiry replay releases the stock and coupon once. A missing remote order after an attempted create retains its hold. |
| 19 | Concurrent expiry and success | Two PostgreSQL connections contend for the parent order lock. The late capture stays on the expired order. |
| 20 | Late capture | The verified capture is recorded while the cancelled order remains closed. |
| 21 | Additional capture | Both receipts are recorded with a finance exception and one operational order. |
| 22 | Prepaid dispatch without evidence | Disposable SQL rejects manual confirmation, starting fulfilment and the dispatch payment predicate on unpaid orders. |
| 23 | Paid orders enter fulfilment | Verified order traverses pick, inspection, packing, shipment, handover and delivery. |
| 24 | Partial refund | A completed inspected return posts the verified partial amount. |
| 25 | Full refund | Verified full pre-handover refund cancels the order and releases its hold. |
| 26 | Duplicate refund | Stable request ID survives replay and the verifier posts one record. |
| 27 | Concurrent refund cap | A second PostgreSQL session waits for the reservation and fails the combined cap. |
| 28 | Delayed completion | Mocked provider supplies pending then success. SQL posts only on success. |
| 29 | Financial reporting | Database verifies separate collections, completed refunds, pending refunds, exceptions and merchant settlement summaries. |
| 30 | COD regression | Existing checkout replay browser test and Phase 2A/2B COD SQL pass. |
| 31 | Phase 2A, 2B and 2C | Database and applicable browser suites pass. |
| 32 | Vendor and Custom Studio | Existing disposable SQL and Studio browser fixtures pass. |
| 33 | Mobile checkout and payment return | Chromium at 320px and 768px passes selected payment, SDK retry and backend confirmation with no horizontal overflow. |
| 34 | Secrets and authorization | Build check, sandbox config tests and disposable buyer, finance AAL2, warehouse and service-role controls pass. |

# Factory1800 Shiprocket Phase 4 acceptance

> **Retired.** This document records the earlier provider implementation. The current launch uses the [local delivery partner contract](FACTORY1800_LOCAL_DELIVERY_PARTNER_CONTRACT.md).

| Evidence class | Result |
| --- | --- |
| Unit and static | ESLint and TypeScript passed. Vitest passed 38 tests. Both Phase 4 Edge entry points passed Deno type-check. |
| Mocked provider and Edge | Six Shiprocket tests verified login and renewal, rate limiting, serviceability, timeout handling, booking recovery, carrier operations and the authenticated callback. Six existing Cashfree provider and webhook tests also passed. |
| Disposable PostgreSQL | Replayed 001–091 using isolated auth and storage fixtures. The Phase 4 suite reported 39 passing assertions and covered package value, payment, locking, booking identity, physical handover, cancellation, owner tracking, reverse and remittance. Phase 2A, Phase 2B, Phase 2C, Cashfree, Vendor operations, inventory concurrency, source and supplier, and Custom Studio suites passed on separate databases. |
| Mocked browser | 34 Chromium fixtures passed. Shiprocket cases covered 320px and 1440px customer tracking explicit warehouse courier booking and checkout advice with an unchanged customer total. The remaining fixtures exercised COD, Cashfree, Phase 2 fulfilment and account flows, Vendor assignment and Studio. |
| Build and SEO | Production-mode Vite compilation and offline SEO passed. Generated 19 indexable URLs and 30 public snapshots. The build emitted a bundle-size advisory. Server credential identifiers were absent from the built UI. |
| Actual Shiprocket | **Blocked.** Requires explicit authorization and a verified safe environment, pickup configuration, account permissions and understanding of possible charges. |
| Authorized Supabase staging | **Blocked.** Requires an isolated hosted project and explicit authorization. |
| Unverified | Production credentials and live effects, merchant/courier charges, live webhook delivery, NDR entitlement and service-specific behaviour, actual cancellation and return timing, and automated merchant report imports. |

## Required scenarios

| # | Scenario | Local evidence |
| ---: | --- | --- |
| 1 | Authentication and renewal | Mock verifies one shared token renewal after HTTP 401 and rate-limit backoff. |
| 2 | Missing configuration | Mock verifies disabled, unapproved and invalid API host configuration. SQL checks database feature defaults. |
| 3 | Serviceable destination | Mock returns an approved carrier and exact provider charge. |
| 4 | Unserviceable destination | Mock returns an empty courier response. |
| 5 | COD-disabled destination | Mock returns prepaid availability with an empty COD list. |
| 6 | Serviceability timeout | Mocked timeout produces an unconfirmed provider response. Checkout’s fallback uses existing shipping rules. |
| 7 | Measured parcel validation | SQL rejects unsupported package weight. Mock checks cm and kg conversions. |
| 8 | Verified prepaid | SQL obtains quotes only after verified capture and inspection. |
| 9 | Eligible COD | SQL allows single-parcel COD and requires the retained order amount. |
| 10 | Unpaid prepaid | SQL rejects a pending order. |
| 11 | Invalid inspection/package | SQL rejects failed inspection or unsupported measurement. |
| 12 | Successful create | SQL records a verified provider order and shipment. Chromium checks explicit booking. |
| 13 | Timeout after remote create | Mock POST loses its response and the exact merchant GET recovers the shipment. |
| 14 | Duplicate booking | Two SQL connections contend for the same order. One can claim the provider write. |
| 15 | AWB | Mock response verifies courier identity and COD mode; SQL stores the AWB. |
| 16 | Label | Mock validates the protected link and SQL records it. |
| 17 | Pickup | Mock verifies request shape and returns a pickup reference. |
| 18 | Manifest | SQL enforces prerequisites. Mock accepts the supported link and rejects an untrusted host. |
| 19 | Multi-package prepaid | SQL verifies allocated paise and separate shipment identities. |
| 20 | Multi-package COD gate | SQL rejects two parcels. Existing COD manual workflow regression passes. |
| 21 | Pickup without commitment | SQL checks inventory after booking, AWB, pickup and an early carrier scan. |
| 22 | Verified physical handover | SQL checks one sale movement across replay and a retained second reservation. |
| 23 | Authenticated webhook | Mocked Edge checks token and verifies the matching shipment through the authenticated provider read. |
| 24 | Invalid token | Mocked Edge rejects the request before processing. |
| 25 | Duplicate and out of order | Edge and SQL fixtures cover replay and rejection of obsolete milestones. |
| 26 | Customer synchronization | SQL owner projection and Chromium show separate parcel milestones. |
| 27 | Cross-customer privacy | SQL returns an empty carrier projection for another buyer. |
| 28 | Pre-handover cancellation | SQL records pending confirmation and retains stock until the ordinary order decision. |
| 29 | Cancellation after handover | SQL rejects the provider cancellation claim. |
| 30 | NDR | SQL queues the verified delivery exception and idempotently claims the documented provider action. Live carrier handling remains unverified. |
| 31 | RTO without automatic restock | SQL proves the scan leaves inventory unchanged. Physical inspection credits the saleable unit once. |
| 32 | Approved reverse pickup | SQL reserves a separate approved return identity, and the mock verifies the reverse response. |
| 33 | Duplicate reverse pickup | SQL returns the existing claim without permission for another write. |
| 34 | Refund authority | SQL confirms reverse delivery leaves the approved return and refund ledger unchanged. The Cashfree suite passes. |
| 35 | Remittance matching | SQL verifies matching, unmatched AWB and replay. No payment receipt is recorded. |
| 36 | Cashfree regression | Cashfree database, Deno and Chromium fixtures pass. |
| 37 | Phase 2A, 2B and 2C | Disposable database suites and applicable Chromium scenarios pass. |
| 38 | Vendor and Custom Studio | Existing Vendor, stock, supplier and Studio database and browser regressions pass. |
| 39 | Credentials and documents | Configuration denies unapproved external calls, SQL denies direct access, mock checks document hosts, and compiled UI contains no server credentials. |
| 40 | Mobile and desktop | Chromium checks verified and staff tracking at 320px and 1440px and verifies warehouse booking controls. |

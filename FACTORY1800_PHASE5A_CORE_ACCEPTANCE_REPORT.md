# Factory1800 Phase 5A core acceptance

Migrations 001–096 replayed in order on disposable PostgreSQL 19.0, followed by a fresh replay through 097. The replay used local Auth and Storage stand-ins and synthetic fixtures for the pre-existing Seller dependencies immediately before migration 023. A bare Supabase reset from Git alone and the hosted migration ledger were outside this verification. Staging uses the target PostgreSQL version defined by the Supabase environment.

**PASS** means a local assertion executed successfully. **MOCKED** means the browser or provider contract used fixtures. **BLOCKED** requires an external prerequisite. **NOT VERIFIED** marks an uncovered path. **FAIL** marks a reproduced failure.

## Final-schema regression

| Suite | Result | Evidence |
| --- | --- | --- |
| Phase 2A | PASS (38 checks) | Roles and MFA, private invoice ownership, inventory and checkout idempotency, concurrent coupon redemption and financial reports. |
| Phase 2B | PASS (81 checks) | Historical COD fulfilment while new COD checkout is disabled, package operations, cancellations, return evidence, inspection, refunds, replacement and invoice gates. |
| Phase 2C | PASS (50 checks) | Publication, public pricing, catalogue search, saved addresses and concurrent default selection, customer pagination past 600 records, order isolation and snapshot preservation. |
| Phase 3 Cashfree | PASS (46 checks) / MOCKED | Failed, dropped, retried, expired, delayed, duplicate, mismatched and additional captures. Verified full and partial refund outcomes, concurrent refund limits and finance review. Mocked Deno cases cover signed webhooks, provider recovery and refund submission. |
| Manual delivery | PASS (40 checks) / MOCKED | City, state and PIN match, private partner costs, parcel contents and histories, optional partner reference, duplicate handover, delay, failed delivery, warehouse inspection, reverse pickup, and historical booking holds. |
| Stock concurrency | PASS | Competing checkout and Admin stock adjustments respect reservations in both lock orders. |
| Vendor and Custom Studio | PASS / MOCKED | Vendor security and Studio phases 2–5 passed in SQL. Browser coverage included review, datasets, support, invoices, settlements, quotations and Studio operations. |

The original address and variant price survived later buyer address edits, staff price edits and product archiving. Disposable COD fixtures are enabled briefly to establish historical inputs. Phase 2B then disables COD before fulfilling those inputs and explicitly checks rejection of new COD orders. The manual suite independently checks the disabled default.

## Admin and storefront coverage

| Area | Result | Evidence and remaining verification |
| --- | --- | --- |
| Products, variants, images, inventory and prices | PASS / MOCKED | Product editor, SKU, drafts, image metadata and failed upload retry, publication, stock changes, public pricing and archive. Actual object upload and retrieval require staging. |
| Categories and subcategories | PASS / NOT VERIFIED | SQL verified parent/child creation, public edits and deactivation. Category browser rendering and catalogue filters passed. Full Admin browser authoring remains open. |
| Customers and orders | PASS / MOCKED | Scoped customer search and pagination, support and warehouse access, owner order detail and permitted workflow actions. |
| Coupons and discounts | PASS / NOT VERIFIED | SQL verified creation, updated total, disabled coupon rejection, promotion publication and removal, concurrent redemption, limits, expiry and cancellation restoration. Full Admin browser authoring remains open. |
| Shipping and partners | PASS / MOCKED | Shipping rates and free threshold reach checkout. Partner creation, search, coverage, deactivation and separate internal cost fields. |
| Homepage, navigation, pages and FAQs | PASS / MOCKED / NOT VERIFIED | Banner edit and deletion, homepage publish/hide and storefront navigation passed in Chromium. Admin changes to navigation, information pages and FAQs reached independent anonymous SQL reads and disappeared when hidden. Full browser authoring remains open. |
| Payments, refunds, reports and CSV | PASS / MOCKED / NOT VERIFIED | Finance authorization, ledger and report arithmetic, exception review and Studio CSV. Independent finance reconciliation and every core export/filter combination remain open. |
| Staff and MFA | PASS / MOCKED / BLOCKED | Scoped SQL permissions and AAL2, mocked challenge and restoration of the requested route. Real provisioning, recovery and revocation need isolated Auth. |
| Storefront catalogue and accounts | PASS / MOCKED | Registration, login and logout, search, filtering, variants, wishlist and bag reload, saved addresses, checkout terms, city and PIN eligibility, and small and large screens. Mail delivery and external identity verification require staging. |
| Storefront fulfilment and after-sales | PASS / MOCKED | Confirmation, order detail, parcel history, staff-recorded updates, cancellation, returns and verified refunds across SQL and browser fixtures. Buyer-facing refund visibility across real devices still needs staging. |

## Build and release evidence

- PASS for ESLint, TypeScript, 37 Vitest tests and the Cashfree Deno checks, including six adapter tests. The optional invoice handler type check could not load its uncached PDF dependency in the offline Deno run.
- MOCKED for Chromium with 114 passed and 12 credentialed tests skipped. No real Auth, Storage or payment environment was used.
- PASS for production compilation. The main chunk measured **614.57 kB minified and 180.50 kB gzip**. Main CSS measured **60.47 kB minified and 13.24 kB gzip**. Vite still emits a chunk-size advisory. Measure cold mobile loading on staging to assess customer impact.
- PASS for offline SEO covering 47 route checks, 19 indexable URLs, 30 public snapshots and zero reported issues. Product snapshots and indexing still need a catalogue-backed environment.
- BLOCKED for live mail, private Storage delivery, provider transactions, partner operations and hosted deployment state.

## Repeat the checks

Run the core SQL suites from new database clones over an explicit Unix socket with the database name prefixes their guards require. See the [Seller baseline preflight](supabase/staging/check_seller_baseline.sql) and [isolated replay notes](FACTORY1800_STAGING_SETUP.md) for the prerequisites.

```sh
npm run lint
npm run typecheck
npm run test:unit
VITE_SUPABASE_URL=https://phase5a-fixture.supabase.co \
VITE_SUPABASE_PUBLISHABLE_KEY=fixture-only E2E_SUPABASE_REF=phase5a-fixture \
E2E_ENVIRONMENT=mock E2E_ALLOW_MUTATIONS=false npm run test:e2e
```

For the SEO build, use the same inert browser configuration with SEO_OFFLINE=1 and set SEO_REPORT_PATH for the generated audit report. Run the SEO check against the same artifact.

# Factory1800 hyperlocal final local test results

| Check | Result | Scope |
| --- | --- | --- |
| PostgreSQL migration and regression run | 335 reported checks passed | Disposable local socket database, migrated from the 109 baseline through 113 |
| Rider portal browser regression | 23 passed | Chromium with synthetic Auth, logistics and finance responses |
| Production PWA browser suite | 2 passed | Chromium verified manifest installability, worker control, offline page, cache scope, access refresh and logout |
| Customer and Admin browser regression | 8 passed | Mocked Cashfree checkout, customer OTP issuance, Admin logistics, same-day and rider-finance settings |
| Unit tests | 45 passed | 37 storefront and Admin, 8 rider portal |
| Lint, TypeScript and production builds | Passed | Both repositories, with offline storefront sitemap generation |
| Apache configuration and response headers | Passed | Disposable local Apache process serving the final production artifact |

## Integrated acceptance

One synthetic same-day order passed checkout eligibility, accepted promise, payment verification, warehouse inspection and packing, rider assignment, physical handover, transit, OTP verification, staff delivery approval and an approved rider settlement. The test also verifies that an unrelated rider cannot submit the OTP, stock is committed once, customer tracking keeps the original promised window, a recorded partial payout leaves the correct balance, and a return can still be approved.

The inherited regressions cover unsupported PINs, insufficient stock, rider capacity and concurrent assignments, cancellation and multi-parcel fulfilment, protected tracking, expired and replayed OTPs, COD reconciliation holds and duplicate settlement payments.

## PWA and performance

- The production manifest passed Chromium's installability check. The service worker controlled the app at the login route. All declared icon and Apple startup dimensions matched their files.
- The production browser checks verified that login does not fetch the signed-in workspace or the narrow-screen desktop photograph. Rider layout tests covered 320, 360, 390, 430, 768 and 1440 px.
- The worker unit and browser checks confirmed that operational navigations, cross-origin API calls and non-allowlisted requests do not create Cache Storage entries. An offline launch returned the public fallback. An already open job disappeared while offline. Reconnection rechecked authorization, and logout kept the job route protected.
- Local Apache served the correct manifest and worker MIME types, the worker and manifest with revalidation, operational HTML with `no-store`, the offline page as public, and hashed assets as immutable. A missing asset returned 404.
- The rider production build's initial minified JavaScript changed from about 555 kB to 494 kB. The public desktop login JPEG changed from about 290 kB to 180 kB. These are artifact sizes measured on local builds. Route splitting also separates jobs, delivery operations, reporting and earnings.

The storefront build still reports the existing chunk-size warning. The rider build reports existing React Router directive warnings. Browser installation was verified in desktop Chromium. Physical-device installation, Apple startup rendering and hosted behavior remain pending. All test orders, payment events, codes and payout references were synthetic.

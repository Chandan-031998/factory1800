# Factory1800 delivery OTP · HD4 test results

| Check | Result | Environment |
| --- | --- | --- |
| Storefront lint, TypeScript and production build | Passed | Local build and offline SEO generation |
| Storefront unit tests | 37 passed | Vitest |
| Storefront browser tests | 4 passed | Chromium with mocked Supabase and Cashfree |
| Rider portal lint, TypeScript and production build | Passed | Local build using a fixture API URL and browser key |
| Rider portal unit tests | 5 passed | Node test runner |
| Rider portal browser tests | 22 passed | Chromium with synthetic authentication and logistics APIs |
| PostgreSQL | 299 reported checks passed | Local Unix socket, migrations through 112, including the HD1–HD3 regression suite |

## Cases verified

- Order Details offers a code for the eligible parcel only. A duplicate tap creates one issue request, cooldown disables regeneration, and the code is absent after reload.
- Rider input masks digits, rejects invalid codes and shows pending staff review after backend confirmation. Existing evidence and return history browser tests passed.
- The database denies code retrieval by a rider or another customer, rejects the wrong assignment and missing MFA, and requires verified handover and an eligible parcel.
- Expiry, replacement, state changes, attempt exhaustion, duplicate invalid requests and successful replays behave as specified. Audits and proof records exclude the code.
- Two simultaneous sessions competed for one valid code. One waited for the order lock. The first confirmed delivery and the second received an already-used response. One canonical transition was recorded.
- Staff approval completes a single parcel. Mandatory photo proof overrides automatic OTP confirmation. The order completes after its final parcel, without another stock commitment or payment verification.

Production builds completed with bundle-size warnings. The rider build also reported existing React Router module directive warnings. Browser and database checks used synthetic data only. SmsHorizon, SMS, WhatsApp and hosted Supabase were outside the test execution.

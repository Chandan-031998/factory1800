# Factory1800 city-wise delivery · HD2 test results

| Check | Result | Environment |
| --- | --- | --- |
| Lint, TypeScript and production build | Passed | Local build with offline SEO generation |
| Storefront and Admin unit suite | 37 passed | Vitest |
| Same-day database suite and inherited HD1, LP2–LP4, inventory and manual dispatch checks | 259 successful checks | Disposable PostgreSQL on a local Unix socket, migrations through 110 |
| Standard, same-day and next-day checkout | 3 passed | Local Playwright with mocked Supabase and Cashfree |
| Admin same-day settings and existing logistics workspace | 3 passed | Local Playwright with mocked Supabase, including window pricing and capacity submission |

## Cases exercised

- A wrong city, unsupported PIN, insufficient stock, an unconfirmed local stock origin or no available rider suppresses a local offer.
- A passed cutoff suppresses today. The next-day offer only appears when the lane allows it. Preparation time and the payment hold must fit before the window. The configured charge and free threshold are reflected in the accepted quote.
- Two independent checkout sessions using distinct SKUs compete for the last hub slot. The losing checkout creates no order and reserves no stock. A parallel warehouse assignment cannot exceed the rider’s limit while checkout reserves the last rider job.
- Retrying an accepted checkout key returns the original order. Provider-backed cancellation and canonical unpaid expiry release delivery capacity with the existing stock workflow.
- The reserved rider handles both parcels of a split order as one job. The first parcel does not release capacity or earn a fee. Final delivery releases the job and applies the agreed fee once.
- The customer can read the accepted window through owner-scoped tracking. Another customer is denied. Changing a fee setting does not change the fee held by an existing order.

Provider events in SQL were synthetic. Hosted Supabase, payment providers, real rider operations and live delivery were not tested. The product estimate and order tracking displays passed TypeScript and build checks. The browser assertions focused on Admin settings and checkout, while the database suite verified estimate eligibility and owner-scoped tracking. The storefront build still reports the existing bundle-size warning and completes successfully.

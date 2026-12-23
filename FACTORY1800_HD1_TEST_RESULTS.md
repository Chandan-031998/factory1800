# Factory1800 managed riders · HD1 test results

| Check | Result | Environment |
| --- | --- | --- |
| Storefront and Admin lint, TypeScript, production build | Passed | Local. The sitemap used `SEO_OFFLINE=1`. |
| Storefront and Admin unit suite | 37 passed | Local Vitest |
| Partner Portal lint, TypeScript, production build | Passed | Local build with a fixture Supabase origin and browser key |
| Partner Portal unit suite | 5 passed | Local Node tests |
| Partner Portal browser suite | 12 passed | Playwright with mocked Supabase on a local port |
| Migration 109 and HD1 SQL suite, including the LP2–LP4 and manual delivery regression chain | Passed, 230 successful checks | Disposable PostgreSQL over a local Unix socket, baseline through 108 |
| Existing LP1 onboarding SQL suite against migration 109 | Passed, 29 successful checks | Separate disposable PostgreSQL database |

## Behavior exercised

- Wrong-email and reused invitations are rejected. A valid rider invitation leaves the application subject to email verification, review and approval.
- A rider can apply and correct their phone number before review. Approval checks motor vehicle documents and creates an inactive rider with a Rider ID. Pending and unenrolled riders cannot access shipment operations.
- Admin can configure cities, zone PINs and hubs, update the rider profile, and store masked payout details. Tests reject overlapping PINs, cross-zone hubs, and activation without a zone.
- An in-zone rider can be assigned through the canonical forward shipment flow. Cross-city and out-of-zone routing is denied, including in the reverse pickup entry point. Changing a zone keeps the rider’s existing assigned parcel visible.
- Suspension denies operations and new private photo access. An unrelated rider cannot read the photo. The application bucket is private and PDF metadata is rejected for a profile photo.
- Legacy approval and invitation, assignment isolation, pickup and delivery transitions, evidence, returns, reporting and settlement regressions passed.

Hosted Supabase, actual mail delivery, signed-link delivery from hosted Storage, real payments, SMS and production access were not tested. The new Admin forms were covered by type/build checks and their underlying database tests. The browser suite exercised the partner portal with fixtures.

The storefront and portal builds still warn about chunks larger than 500 kB. The portal build also reports React Router directive warnings. Builds completed successfully.

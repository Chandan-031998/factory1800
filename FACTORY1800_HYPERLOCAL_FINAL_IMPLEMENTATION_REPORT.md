# Factory1800 hyperlocal delivery · final local implementation

The existing Logistics Partner Portal is now installable as a Progressive Web App. Its production origin remains `https://logistics.shopfactory1800.com`. It uses the same web application and operational permissions.

## Portal changes

- The web manifest defines the Factory1800 name, standalone mode, launch route, scope, colors and install icons. The portal includes an Apple touch icon and portrait startup images for four viewport sizes. Supported browsers can show an install action, and Safari users have home-screen installation guidance.
- The login bundle loads separately from the rider workspace. Jobs, delivery cases, earnings and reporting load on demand. The desktop login photograph is smaller and stays off narrow screens. Polling pauses in hidden or offline tabs and avoids overlapping requests.
- The service worker serves navigations from the network and supplies a public offline page when the request fails. Its cache is limited to that page, its stylesheet and exact JavaScript and CSS assets from the build. Auth, delivery, customer, OTP, payment and settlement data use network requests outside Cache Storage.
- When an open portal loses its connection, it hides the workspace and removes its active controls. Reconnection mounts the protected route again and reads the current profile, operational access and route data. A request submitted just before disconnection may already have reached the server. The refreshed state is authoritative.

## End-to-end flow

Local acceptance takes one synthetic order from a server-validated same-day promise through verified payment, warehouse inspection and packing, rider acceptance, warehouse handover, transit, customer OTP, staff delivery approval and a partial settlement payment. It checks that customer tracking retains the original promise, physical handover consumes stock once, an unrelated rider cannot verify delivery, and the rider sees the correct outstanding balance. Existing return and inspection checks run in the inherited suite.

The PWA adds no database migration. The latest migration remains HD5 rider finance, version 113. Hosted acceptance, Cashfree configuration, SmsHorizon activation, external rider enrollment and production deployment are pending.

- [Database manifest](FACTORY1800_HYPERLOCAL_DATABASE_MANIFEST.md)
- [Rider PWA deployment guide](FACTORY1800_RIDER_PWA_DEPLOYMENT_GUIDE.md)
- [SmsHorizon configuration guide](FACTORY1800_SMSHORIZON_CONFIGURATION_GUIDE.md)
- [Local test results](FACTORY1800_HYPERLOCAL_TEST_RESULTS.md)
- [Final acceptance checklist](FACTORY1800_HYPERLOCAL_FINAL_ACCEPTANCE_CHECKLIST.md)

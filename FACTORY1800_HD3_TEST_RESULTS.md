# Factory1800 mobile rider portal · HD3 test results

| Check | Result | Scope |
| --- | --- | --- |
| Lint, TypeScript and production build | Passed | Logistics portal with a fixture API URL and browser key |
| Unit tests | 5 passed | Protected routes, hosting fallback and CSV export |
| Chromium E2E | 21 passed | Synthetic authentication and mocked logistics APIs |
| PostgreSQL | 268 checks passed | Disposable local database, migrations through 111 |

## Browser coverage

- At 320, 360, 390, 430, 768 and 1440 px the dashboard and jobs fit the viewport without horizontal overflow. The tests cover the desktop rail and fixed bottom navigation, promised windows, eligible earnings, shipment details and gated contact links.
- Registration, email confirmation, login, password recovery and the managed-rider application run through the existing frontend flows. Auth screens at 320 px were also checked for horizontal overflow.
- An enrolled partner can accept an assignment, acknowledge collection, record transit and submit private proof for staff review. A suspended user is blocked from opening a job deep link.
- Offline state disables operational submission. Two taps produce one request. A failed request shows an error and its retry uses the same operation ID.
- Existing settlement statements, report CSV, notifications and protected deep links pass their regression tests.

## Database coverage

The suite runs HD2 and its inherited dispatch, inventory, LP2–LP4 and HD1 checks before verifying HD3. The additional checks cover own-assignment windows, cross-partner isolation, historical promises, authorized queue counts and eligible fees, missing MFA, suspended riders, non-partners, and the input bound on assignment lookups.

Browser verification used Chromium with emulated viewport widths. Hosted Supabase, production sign-in, physical phones, real deliveries and real payment providers were outside the local test scope. Vite completed with warnings about the bundle size and React Router's module directives.

# Factory1800 rider finance · HD5 test results

| Check | Result | Scope |
| --- | --- | --- |
| Storefront and Admin lint, typecheck and build | Passed | Fixture API origin, offline SEO generation |
| Rider portal lint, typecheck and build | Passed | Fixture API origin |
| Unit tests | 42 passed | 37 storefront and Admin, 5 rider portal |
| Admin browser tests | 4 passed | Rates and holds, disabled collection, existing logistics queue and delivery configuration |
| Rider browser tests | 23 passed | Earnings period and balances, plus existing rider workflow regressions |
| PostgreSQL | 324 reported checks passed | Disposable local cluster, migrations through 113, including inherited HD1–HD4 suites |

## Verified scenarios

- Prepaid deliveries appear in the correct rider's summary. Proposed amounts and approved earnings remain separate. Daily, weekly and monthly activity retain distinct dates and sources.
- The local ₹65 test rate is copied at assignment. The reverse pickup test uses its separately configured rate. Existing HD2 promised fees and historical records pass the inherited checks.
- Manual incentives, additional charges and adjustments pass the existing settlement approval workflow. A partial payout reduces the approved outstanding balance. Replaying its reference records one payment.
- The independent collection gate rejects a COD case while disabled. Synthetic COD fixtures temporarily use checkout settings inside a rolled-back local transaction. Checkout is switched off before reconciliation is exercised.
- A short cash report enters discrepancy review. An unauthorized rider cannot verify a collection or view another rider's case. A UPI report or bare payment reference cannot verify payment.
- Admin evidence records a cash deposit or a credit to the configured merchant account. Duplicate receipt operations are idempotent. A different account is rejected. After explicit finance verification, only the verified cases become eligible for settlement.
- Canonical COD payment confirmation is blocked before the tracked collection is reconciled. The HD5 verification call itself leaves the order payment status unchanged.

The production builds completed with existing bundle-size warnings. The rider build also reported the existing React Router module directive warning. All tests used synthetic data. No Cashfree, banking, messaging, hosted database or live payout operation was invoked.

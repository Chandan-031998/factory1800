# Phase 3 release readiness

| Gate | Status |
| --- | --- |
| Factory1800 code and forward-only migration review | Ready for review |
| Unit, mocked provider, disposable database and mocked Chromium evidence | Passed locally. See the [acceptance report](FACTORY1800_PHASE3_ACCEPTANCE_REPORT.md). |
| Actual Cashfree sandbox | **Blocked.** Requires authorized sandbox credentials, an allowlisted staging domain and explicit approval for synthetic payments and refunds. |
| Authorized Supabase staging | **Blocked.** Requires a designated isolated project and explicit authorization. |
| Merchant settlement reconciliation | **Mocked merchant summaries verified.** Live entitlement, order-level matching, unmatched settlement lines and a refund-specific adjustment breakdown remain unverified. The merchant summary importer is off by default. |
| Production release | **Out of scope.** All Cashfree initiation gates default to off. |

## Review sequence

1. Review the [migration manifest](FACTORY1800_PHASE3_DATABASE_CHANGE_MANIFEST.md) and verify the local and external evidence is classified separately.
2. After authorization, use the [configuration guide](FACTORY1800_CASHFREE_CONFIGURATION_GUIDE.md) to set up staging. Exercise synchronous and delayed payment, webhook retries, terminations, inventory release, ledger and document evidence, and asynchronous full and partial synthetic refunds.
3. Confirm the pinned webhook format and provider response fields against actual sandbox delivery. Compare captured and refunded amounts with the Cashfree sandbox dashboard and Factory1800 ledgers.
4. For late or additional captures, match signed event and provider payment evidence in the finance exception queue. A stock or refund decision requires a separate authorized finance resolution. The Phase 3 order-level refund flow cannot safely select one capture when a provider order has multiple successful payments.
5. Leave the Cashfree initiation flags off outside the approved test window. Allow existing intents to reconcile before removing sandbox access.

The shared Phase 3 implementation-report filename already contained the earlier commercial quotations report. The Cashfree report is at the top and the earlier report is preserved below it.

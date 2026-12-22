# Cashfree sandbox configuration

Use this checklist only after explicit approval for a disposable Supabase staging project, merchant sandbox access and synthetic test transactions. Keep the hosted schedule disabled.

| Supabase Edge secret | Value for initial setup |
| --- | --- |
| `CASHFREE_ENVIRONMENT` | `sandbox` |
| `CASHFREE_API_VERSION` | `2026-01-01` |
| `CASHFREE_APP_ID` | `your-sandbox-app-id` |
| `CASHFREE_SECRET_KEY` | `your-sandbox-secret-key` |
| `CASHFREE_RETURN_URL` | `https://your-staging-store.example/payment/return` |
| `CASHFREE_NOTIFY_URL` | `https://your-isolated-project.supabase.co/functions/v1/cashfree-webhook` |
| `CASHFREE_SANDBOX_ENABLED` | `false` until staging verification begins |
| `CASHFREE_ONLINE_ENABLED` | `false` until checkout testing is authorized |
| `CASHFREE_REFUNDS_ENABLED` | `false` until refund testing is separately authorized |
| `CASHFREE_SETTLEMENTS_ENABLED` | `false` until isolated merchant settlement read access is approved |

1. Verify the target project is isolated. Verify the full migration ledger through 097, including the Cashfree foundation 082–086, retirement 092, manual-delivery 093–096, and payment review guard 097. Configure `cashfree-checkout` and `cashfree-webhook` per the repository’s Supabase function configuration. Verify standard Edge runtime variables `SUPABASE_URL`, `SUPABASE_ANON_KEY` and `SUPABASE_SERVICE_ROLE_KEY` are provided through Supabase.
2. Add credentials through Supabase Edge secrets. The storefront uses its usual public Supabase settings. Keep Cashfree credentials out of `VITE_*`, tracked configuration, logs and build artifacts.
3. Add the HTTPS staging storefront domain to Cashfree’s website allowlist. Register the sandbox webhook with version `2026-01-01` and the success, failed and user-dropped payment events. [Cashfree Hosted Checkout](https://www.cashfree.com/docs/payments/online/web/redirect) [Payment webhook events](https://www.cashfree.com/docs/api-reference/payments/latest/payments/webhooks)
4. Use Admin Shipping configuration or the approved database setup to register synthetic platform product IDs and the test shipping method and PIN. Add an active manual delivery partner for the synthetic destination and supply the matching city, state and PIN. Add variants with disposable inventory and prepare a synthetic coupon and buyer. `cashfree_settings.hold_minutes` defaults to 30 with an allowed range of 15–120 minutes. Existing Phase 2B production pilot controls are independent.
5. For approved checkout tests, enable `CASHFREE_SANDBOX_ENABLED` and `CASHFREE_ONLINE_ENABLED` on Edge and set `cashfree_settings.enabled` to true in isolated staging. Confirm the eligible buyer sees Cashfree and an unsupported destination is blocked before reservation. Keep storefront COD disabled.
6. For approved synthetic refund tests, enable `CASHFREE_REFUNDS_ENABLED` and `cashfree_settings.refund_enabled` with a dedicated Admin AAL2 session. Exercise one full cancellation and one inspected partial return. Confirm an authenticated provider read establishes the refund outcome. Confirm a second or conflicting capture keeps any new refund submission on finance hold. Existing provider refund records remain available for reconciliation.
7. For approved settlement verification, enable `CASHFREE_SETTLEMENTS_ENABLED` for an isolated merchant sandbox. From Customer Payments, import the last seven days and follow the page controls. Compare IDs, UTRs, statuses and totals with the provider report. [Cashfree Get All Settlements](https://www.cashfree.com/docs/api-reference/payments/latest/settlement-reconciliation/get-all-settlements)
8. Close the test window by disabling online and refund initiation flags in both places. Keep sandbox status reads and signed webhook processing available during reconciliation of open attempts. Disable the sandbox runtime after open activity is resolved.

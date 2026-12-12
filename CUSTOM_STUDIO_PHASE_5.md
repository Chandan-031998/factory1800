# Factory1800 Custom Studio Phase 5

## Using the release

- **Customer → My Custom Orders** shows counts for requests, outstanding quotations and designs, balances due, active orders and completed orders. The order page contains the request and order numbers, the product or reference image when available, the approved design, the dated progress timeline, messages, payment records, shipping and support. Customers may enter billing details before confirmation and can request cancellation within the configured window.
- **Custom Studio → Customisation Requests → Production** is where administrators verify manual payments and refunds, record direct Factory1800 expenses, review support and cancellation requests, and manage fulfilment. An accepted quotation, current customer approval and verified advance are required before confirmation. A zero-advance order can be confirmed explicitly. Dispatch requires the full balance and, where applicable, a passed inspection.
- **Custom Studio → Financial reports** shows order value, receipts, refunds, balances, recognised revenue, Factory1800 costs, vendor cost, payables, remittances and gross margin. Choose day, month, year, category, product or vendor. Export CSV or use the browser’s print-to-PDF. Outstanding vendor settlements link to the relevant production order.
- **Vendor Custom Orders → Settlements** shows vendor-only figures and downloadable statements. Administrators can record externally transferred advances and partial or final payments, attach private proof, and reverse an incorrect payment through a separately audited adjustment.
- **Custom Studio → Settings**, **Categories**, and **Manufacturers** control new-request availability, quantity and upload limits, default quotation validity, advance percentages, written specification or mockup approval, production stages, quality checks, notification text, cancellation and refund policies, and vendor payment gates. Category advance defaults apply to new quotes. An individual quote may override the percentage. Both design review options require explicit customer approval.

## Database and security

| Schema | Purpose and access |
| --- | --- |
| Existing `customisation_requests`, `customisation_production_orders`, `customisation_categories`, `customisation_settings` | Adds billing details and issuer snapshots, unique `F18-CO-` references, category advance and design defaults, upload policy, and commerce settings. Existing customer, vendor and MFA admin access is preserved. |
| `customisation_payment_links`, `customisation_payment_ledger`, `customisation_payment_events`, `customisation_pending_gateway_refunds` | A single active link per request, append-only verified INR payments and refunds, webhook event deduplication, and reconciliation for a refund received before its capture. Only server-side service-role RPCs can apply gateway events. Customers see only their own payment projection. |
| `customisation_order_costs`, `customisation_order_service_requests` | Immutable direct cost entries with correction transactions, plus owned support and cancellation requests with administrative decisions. Costs are available only to MFA administrators. |
| `customisation_settlement_proofs`, `customisation_vendor_payment_adjustments` | Proof reservations and append-only reversal entries linked to the existing vendor settlement ledger. Adjustments are available to the associated vendor and authorised administrators. Proof is restricted to MFA administrators. |
| `customisation_notification_templates`, `customisation_notification_deliveries`, `customisation_email_outbox` | Reusable in-app templates, per-recipient deduplication and optional email delivery leases. Outbox email addresses and lease operations are server-only. |

New tables have RLS enabled and no direct browser grants. RPCs enforce ownership, approved vendor membership, MFA admin access or service-role-only reconciliation as appropriate. Financial references have unique constraints, and transaction and correction rows reject updates and deletes. Progress, document and settlement projections expose only the data required by the caller. The signed webhook authenticates the original bytes and binds the provider reference, captured amount and currency to a reserved payment. The browser’s return URL only reloads the order details.

The migration creates the private `customisation-settlement-proofs` bucket. It accepts PDF, JPEG, PNG and WebP files up to 10 MB. Writes require an MFA administrator and a reservation tied to a recorded payout. Files are immutable through client Storage grants. The app issues 60-second signed downloads. Existing reference, design and manufacturing evidence stay in their private Phase 2–4 buckets. Invoice, receipt, refund and settlement PDFs stream through the authenticated document function with a private, no-store cache policy.

Revenue is recognised when delivery is recorded, net of quoted tax. Delivered-order refunds reduce recognised revenue proportionately to the original quotation’s tax-inclusive total. Receipts and advances are reported as cash collections. Record actual Factory1800 costs separately from vendor settlements to avoid double-counting. Vendor cost is recognised at delivery and vendor remittances use their ledger dates. Outstanding amounts are current balances for orders confirmed in the selected period.

## Staging and rollout

1. Confirm the staged project has the vendor foundation required by migrations 023–029. Apply or verify migrations **030 → 031 → 032 → 033** in that order. Migration 033 is additive. It gives existing production orders references and copies their verified original advance into the ledger. Reconcile any historical payments, refunds or costs recorded outside the app. Confirmed historical references and source payment records are retained. [Supabase migration documentation](https://supabase.com/docs/guides/deployment/database-migrations)
2. On the intended staging project, inspect history and dry-run the application. Use `--linked` in place of `--remote` if your installed CLI uses the older flag. After reviewing the migration list, apply it with the same hosted target. No database reset is required.

   ```bash
   supabase migration list --remote
   supabase db push --dry-run --remote
   supabase db push --remote
   supabase functions deploy customisation-quotation-pdf
   supabase functions deploy studio-payments
   supabase functions deploy studio-documents
   supabase functions deploy studio-email
   ```

3. Deploy `dist/` with the existing SPA fallback to `index.html`. Confirm direct routes for `/account/custom-orders/:id`, `/seller/custom-orders` and `/admin/custom-studio/finances`. Configure the legal business name, address, applicable GST number and invoice prefix in the existing website billing settings.
4. Configure Razorpay sandbox credentials, ensure automatic capture is enabled, and register the webhook for `payment_link.paid`, `payment_link.expired`, `payment_link.cancelled` and `refund.processed` at `https://PROJECT_REF.supabase.co/functions/v1/studio-payments`. Use separate API and webhook secrets. Enable customer checkout only after the endpoint is configured. Test a failed payment, approved capture, replayed webhook, expired link, refund and remaining balance before switching to live credentials. [Razorpay Payment Links](https://hdfcbank-collectnow-docs.razorpay.com/api/payments/payment-links/), [Razorpay webhook validation](https://hdfcbank-collectnow-docs.razorpay.com/webhooks/validate-test/).
5. Run a hosted two-role and two-vendor smoke test. Exercise cross-account denials, document download, storage proof uploads and short-lived links, written or mockup approval, confirmation, rework, final payment, dispatch, delivery, settlement and report reconciliation. Use isolated credentials for regular checkout and order mutations. Keep Razorpay checkout disabled while investigating errors. Authenticated webhooks can continue reconciling existing transactions while checkout is disabled.

### Environment variables

| Location | Values |
| --- | --- |
| Storefront | Existing `VITE_SUPABASE_URL`, `VITE_SUPABASE_PUBLISHABLE_KEY`, `VITE_SITE_URL`. |
| Supabase runtime | Supabase-provided `SUPABASE_URL`, `SUPABASE_ANON_KEY` and server-only `SUPABASE_SERVICE_ROLE_KEY`. Customer documents use the caller’s JWT. |
| Razorpay Edge secrets | `STUDIO_RAZORPAY_ENABLED=true`, `STUDIO_RAZORPAY_KEY_ID`, `STUDIO_RAZORPAY_KEY_SECRET`, `STUDIO_RAZORPAY_WEBHOOK_SECRET`, and `STUDIO_STOREFRONT_ORIGIN` as the canonical HTTPS origin. Keep all of these outside Vite. |
| Optional email Edge secrets | `STUDIO_EMAIL_RELAY_URL`, `STUDIO_EMAIL_RELAY_TOKEN`, a separate random `STUDIO_EMAIL_RUNNER_SECRET`, and `STUDIO_STOREFRONT_ORIGIN`. Configure a trusted scheduler to POST to `studio-email` using the runner bearer secret. Enable queuing in Studio Settings after the relay is ready. |

In-app notifications work without provider credentials. For email, the relay accepts JSON fields `to`, `subject` and `text` with a bearer token and must honour the stable `Idempotency-Key` header. A successful relay response acknowledges the enqueue. Failed deliveries retry with leased batches and exponential backoff. SMS and WhatsApp delivery are optional integrations awaiting providers and consent configuration.

## Implementation files

| Area | Files |
| --- | --- |
| Migration and database tests | [Migration 033](supabase/migrations/202612120033_custom_studio_commerce.sql), [Phase 5 SQL regression](supabase/tests/custom_studio_phase5.test.sql) |
| Customer and admin commerce | [Commerce components and API](src/features/studio-commerce), [Customer orders](src/features/custom-studio/CustomOrders.tsx), [Wizard](src/features/custom-studio/StudioWizard.tsx), [Tracking](src/pages/TrackOrder.tsx), [Admin request](src/features/studio-management/AdminRequest.tsx) |
| Configuration and access | [App routes](src/App.tsx), [Studio navigation](src/features/studio-management/Navigation.tsx), [Admin settings](src/features/studio-management/Configuration.tsx), [Design review](src/features/studio-management/DesignPanel.tsx), [Quotation](src/features/studio-management/QuotePanel.tsx), [Account notifications](src/pages/Account.tsx), [admin notifications](src/components/admin/AdminLayout.tsx), [RPC types](src/types/database.types.ts) |
| Payments, documents and email | [Gateway](supabase/functions/studio-payments/index.ts), [finance PDFs](supabase/functions/studio-documents/index.ts), [email queue worker](supabase/functions/studio-email/index.ts), [Edge configuration](supabase/config.toml), [quotation PDF](supabase/functions/customisation-quotation-pdf/quotation.ts) |
| Production and settlement | [Production desk](src/features/studio-manufacturing/ProductionDesk.tsx), [Settlement controls](src/features/studio-commerce/SettlementTools.tsx) |
| Browser and unit regressions | [Studio workflows](e2e/studio-management.spec.ts), [Product editor fixtures](e2e/product-editor.visual.spec.ts), [Webhook verification](src/features/studio-commerce/webhook.test.ts) |

## Verification and open integrations

- Six Phase 5 SQL scenarios and a legacy order and verified payment backfill passed in disposable PostgreSQL. They cover account isolation, partial/manual payments, immutable transactions, reference assignment, duplicate and out-of-order gateway events, refunds, failed QA and rework, balance and dispatch gates, recognised revenue, private documents, support, cancellation and email leases. Phase 4 vendor selection, QA and settlements also passed in the prior-schema regression.
- The live gateway, hosted database migration, production documents and hosted signed URLs, scheduled email delivery, and a fully credentialed browser run are pending staging verification. Payment acceptance is disabled until explicitly configured. COD and regular cart checkout retain their existing implementation.
- Razorpay refunds are issued through the provider dashboard and tracked by the signed webhook. Authorised admins can record refunds against manually paid transactions. Vendor transfers and courier bookings remain external operations. The existing quotation supports a configurable rate per quotation. A mixed-rate tax invoice within one quotation is outside this implementation.
- Finance tax, accounting and retention settings should be checked against the merchant’s actual requirements before invoices are issued. The PDFs use standard Helvetica and substitute glyphs outside its supported character set.

Final checks passed TypeScript, lint, 10 unit tests, and the Vite production build. Chromium passed 42 tests, including 15 public catalogue and storefront checks on the configured local app. The 12 credentialed mutation tests were skipped because an isolated authenticated project was unavailable. Deno checked the payment, email and both document functions. Synthetic quotation and finance PDFs rendered and paginated successfully. Vite emitted its existing bundle-size warning.

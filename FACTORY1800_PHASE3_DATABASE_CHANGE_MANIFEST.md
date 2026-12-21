# Cashfree database change manifest

Baseline ends at migration 081. The Cashfree migrations follow in ascending order.

| Migration | Change |
| --- | --- |
| [082 Checkout](supabase/migrations/202612210082_cashfree_checkout.sql) | Extends the order payment method constraint. Adds private settings, intents, attempts and exceptions. Reuses one authoritative checkout writer for COD and service-verified prepaid orders. Retains the public `create_order` overloads. Extends platform enrolment and dispatch guards. |
| [083 Reconciliation](supabase/migrations/202612210083_cashfree_reconciliation.sql) | Adds service-only capture verification and delivery deduplication. Posts INR captures to `payments`, records exceptions, serializes confirmation and reservation release, and exposes the owner’s payment projection. |
| [084 Refunds](supabase/migrations/202612210084_cashfree_refunds.sql) | Adds disabled-by-default refund settings and a private refund request registry. Checks AAL2, verified capture and inspected return limits. Guards the refund ledger and handover. Adds a paginated Admin payment RPC. |
| [085 Recovery](supabase/migrations/202612210085_cashfree_recovery.sql) | Adds trusted eligibility, the provider creation marker and conservative missing-provider recovery. |
| [086 Reporting](supabase/migrations/202612210086_cashfree_reporting.sql) | Wraps the preceding reporting function and preserves its authorization and totals. Adds Cashfree collections, pending refunds, exceptions and a separate merchant settlement summary register and period totals. The total stays unavailable until a successful summary is imported for the period. |

Reused records include `orders`, `order_items`, inventory reservations and transactions, `coupon_usage`, `payments`, `payment_events`, `refunds`, `return_requests`, `core_return_lines`, `core_fulfilments`, `shipments` and `notifications`. The new tables hold provider mappings, requests and reconciliation evidence. Financial receipts and refunds keep their existing primary ledgers.

The new tables have RLS and no public or authenticated direct access. The service role reads private mappings and invokes controlled mutations. Customer projections enforce ownership. Finance actions require an administrator with AAL2. Phase 2A reporting roles keep aggregate report access.

Rollback of availability uses the online and refund flags in Edge and the settings row. Retain the schema and evidence while outstanding payment and refund intents reconcile.

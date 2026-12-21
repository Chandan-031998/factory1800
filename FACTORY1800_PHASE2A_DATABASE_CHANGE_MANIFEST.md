# Factory1800 Phase 2A database change manifest

**21 December 2026 · Forward-only plan · No production application**

## Apply order and objects

| Order | Migration | Changes and dependencies |
| --- | --- | --- |
| 1 | [067 checkout integrity](supabase/migrations/202612210067_checkout_integrity.sql) | Adds nullable orders.checkout_intent. Extends calculate_cart response with deterministic checkout_terms and snapshot fields. Adds a nine-argument create_order overload and keeps the seven-argument wrapper. Adds checkout address normalization, cart item serialization and cart lifecycle triggers. Revokes direct coupon-usage writes. Uses 001–022 checkout/RLS, 039 assignment/inventory guard, 040 allocation and cart primitives and 042 write cutover. |
| 2 | [068 order integrity](supabase/migrations/202612210068_core_order_integrity.sql) | Adds core order authorization, dispatch payment predicate and order-specific stock movement helper. Replaces update_order_status, cancel_my_order, expire_abandoned_orders and upsert_shipment with current signatures. Relies on 003 ledger/shipment tables, 015 original upsert, 039–043 vendor/order protections, and 067 snapshot and reservation writes. |
| 3 | [069 financial reporting](supabase/migrations/202612210069_core_financial_reporting.sql) | Replaces admin_dashboard while preserving existing result keys and adding booked/pending/COD/cancelled metrics. Uses 067 intent snapshot, core ledger and existing 013/020 permissions. Scopes report detail for non-admin report readers. |
| 4 | [070 staff role values](supabase/migrations/202612210070_core_staff_role_values.sql) | Adds four enum values. This migration must finish in a committed transaction before 071 uses the values. Existing role codes and assignments are untouched. |
| 5 | [071 staff permissions and policies](supabase/migrations/202612210071_core_staff_permissions.sql) | Inserts scope-defined role and permission mappings, with zero user assignments. Restricts invoice metadata and private-object staff reads to AAL2, and keeps invoice writes in trusted issuance. Limits browser inventory/ledger mutations and preserves existing vendor guard. Requires migrations 020 and 070 and existing Storage policies. |

## Effective access after migration

| Resource | Intended access |
| --- | --- |
| Checkout and quote | Authenticated execution only; buyer owns the active cart, selected saved address and order. Calculated terms are comparison data. Internal helper functions are not browser-executable. Order mutation grants from 042 remain revoked. |
| Orders and shipments | Existing reads remain RLS-constrained. Scope-authorized orders staff or admin at AAL2 can perform core operational RPCs. Customer cancellation is a separate owned order RPC. Platform dispatch requires carrier/tracking; vendor evidence and parent guard continue to apply. |
| Payments, refunds and coupon use | Direct core money writes remain revoked. Existing admin AAL2 confirmation/refund functions are the financial write paths. Coupon-use writes happen inside trusted order creation and existing release trigger. No provider workers are enabled. |
| Inventory | Catalogue clients can initialize inventory with zero reserved quantity and update only reorder threshold directly. Browser ledger inserts are limited to positive, matching initial stock records. Balances, holds and movement history use authorized RPC/transaction paths. Vendor stock protections and child records remain. |
| Financial reporting | Dashboard execution requires admin or reports.read and AAL2. Report-only callers receive aggregates without the recent identity/order rows unless independently authorized. Receipts/refunds use ledger record time, bookings use order creation time, and graph/day grouping uses Asia/Kolkata. |
| Invoices | Buyer own reads remain covered by policy. Staff cross-customer metadata/object reads require AAL2 in addition to existing authorization. Authenticated browser writes to invoice rows/private objects are barred; trusted issuance keeps its service path. No browser service credential is introduced. |

Database assurance relies on server-verified JWT claims and grants, including role checks at the transaction boundary. [Supabase MFA guidance](https://supabase.com/docs/guides/auth/auth-mfa) · [Supabase RLS guidance](https://supabase.com/docs/guides/database/postgres/row-level-security) · [PostgreSQL locking](https://www.postgresql.org/docs/17/explicit-locking.html)

## Preservation and rollout prerequisites

- No existing tables are dropped or truncated. Migrations do not backfill, rewrite or delete historic orders, inventory movement rows, invoices, customer data or vendor history, or change existing staff assignments. Historical orders have null checkout_intent until a new order is placed under 067.
- Verify staging identity, complete migration history through 066, effective grants, Auth/Storage schema, extensions and Seller baseline dependencies. Compare configured order/payment/shipment enum values with the expected schema before relying on the policies. Reconcile outstanding stock and already-dispatched orders with missing/manual parcel evidence using authorized documented adjustments.
- Apply these migrations in order in authorized staging; deploy coordinating Edge and browser changes in the same acceptance window after the DB functions exist. Test both checkout API signatures and verify PostgREST exposes the overload. No production link, credentials, gateway account or shipment is required for the disposable test.
- Provision scoped staff only with separate authorization, verified MFA and documented duties. Select a controlled platform-stock pilot assortment based on actual ownership and assignment records. Existing supplier child workflows remain the responsibility of their current operators.

## Recovery strategy

Keep the deployed booking and financial records when a release fails. If a migration transaction fails before commit, resolve the error against the staging schema and reapply that uncommitted migration. Enum values in committed 070 are harmless until mapped or assigned and should remain. For post-commit faults, pause affected checkout/fulfilment entry points, preserve historical snapshots and ledgers, and review a narrow compensating forward migration. Do not restore the old unsafe dispatch or browser write privileges to recover UI availability. Review in-flight payments and parcels before resuming. Maintain a staging schema backup using approved procedures; never reset a shared or production database.

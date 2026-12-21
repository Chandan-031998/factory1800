# Factory1800 Phase 2B database change manifest

The local chain contains 76 migrations. Phase 2B adds versions 072–076. Versions 001–071 are unchanged and replay in order. Version 070 commits in its own migration before version 071 uses the new enum values.

| Version | Database changes |
| --- | --- |
| [072](supabase/migrations/202612210072_platform_fulfilment.sql) | Adds the default-off pilot, approved product list, method PIN rules, enrolment, cancelled quantities, current picking/QC state, packages, package items, append-only fulfilment events and dormant provider records/events. Adds the parcel foreign key and staff-recorded status to `shipments`. The historical unique order index applies to rows without a package. A second unique index allows one shipment per package. Adds checkout enrolment, vendor child prevention and parent order state guards. Keeps the historical `upsert_shipment` signature and routes pilot work to the new operation RPC. |
| [073](supabase/migrations/202612210073_platform_fulfilment_operations.sql) | Adds `core_fulfilment_operation`. Reuses Phase 2A order status, payment and stock checks with partial-quantity and voided-parcel handling. Keeps customer cancellation and historical COD RPC signatures. Pilot COD calls the private existing ledger writer after the new amount, date and evidence checks. |
| [074](supabase/migrations/202612210074_platform_shipping_configuration.sql) | Adds `core_shipping_settings`, validates serviceability and rate consistency at checkout, and makes settings writes available through a scoped AAL2 RPC. Adds the owner-scoped progress RPC and explicit customer shipment projection. Updates history RLS to protect pilot staff IDs and notes. |
| [075](supabase/migrations/202612210075_platform_returns.sql) | Adds private return line quantities, per-line refund caps, disposition, item selection, role-scoped review and protected evidence. Keeps legacy return/refund entry points and private ledger logic with the original argument names. The original reverse pickup RPC remains the logistics entry point for approved returns. |
| [076](supabase/migrations/202612210076_platform_fulfilment_reporting.sql) | Updates `admin_dashboard` to use active unit quantities, reporting of partial cancellation value and the existing payment/refund ledger. Extends the existing service-role invoice reservation with a final pilot line snapshot and blocks early pilot issuance. |

## Integrity and preservation

- Checkout keeps both `create_order` signatures and the quote contract. Pilot enrolment occurs inside checkout and cannot survive a failed order allocation. The trigger blocks vendor child insertion for pilot orders. Existing allocations, earnings, orders, inventory transactions, returns, shipments and invoices are retained.
- Writers lock the parent order before reading or mutating package, reservation or return state. Handover verifies the order’s remaining reservation ledger and locks affected inventory rows in variant ID order. Each successful parcel/variant has one `sale` transaction. Active units cannot be overpacked or committed again.
- Full cancellation uses the existing stock release path adjusted for cancelled units. Partial cancellation separately logs a release, updates cumulative cancelled quantity and allocates the original fixed discount and tax by unit. Original quantities and checkout terms remain available for reconciliation.
- New internal tables enable RLS and revoke direct browser grants. Customer read RPCs filter by `auth.uid()`. Staff RPCs check AAL2 and permissions. Submitted pilot return evidence stays private and immutable for browser clients. Existing general storefront and vendor RPC grants are retained except where pilot-only checks or canonical shipping writes require narrower paths. [PostgreSQL row security](https://www.postgresql.org/docs/current/ddl-rowsecurity.html) · [Supabase MFA assurance](https://supabase.com/docs/guides/auth/auth-mfa)

## Isolated staging prerequisites and recovery

1. Compare applied migration history through 071 and confirm PostgREST sees both checkout signatures. Apply 072–076 in order in an explicitly authorized isolated project with the pilot disabled. Deploy the matching client and catalogue invoice edge function there before pilot activation.
2. Verify the new RPC schema through the gateway, real AAL1/AAL2 role boundaries, private storage and signed paths, invoice issuance, legacy shipments, and a full test order with multiple parcels.
3. Configure verified serviceable PINs and approved platform products with Admin Settings. Existing external integrations and the provider event tables require no activation for a manual pilot.
4. For an operational pause, disable the pilot in Admin Settings. Existing pilot orders retain their records and guards. If checkout should stop completely during the pause, use the existing COD setting or deactivate the relevant methods. Reconcile stranded operations against the append-only events and stock ledger. Use a forward fix for schema issues and preserve recorded orders and transactions.

Real Supabase staging and edge deployment are **NOT VERIFIED**. No production migration was applied.

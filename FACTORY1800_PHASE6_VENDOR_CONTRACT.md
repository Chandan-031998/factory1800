# Factory1800 Phase 6 Vendor payments and settlements

This contract covers catalogue fulfilments with agreed supply price snapshots. Customer collections and refunds, supplier invoices, Custom Studio payments, and vendor settlement payments retain their respective identities.

## Authoritative records

- `orders` provides the customer payment and delivery states. `vendor_orders` and delivered `vendor_order_items` supply the exact vendor, delivery reference, quantity and agreed unit price.
- `vendor_transactions` retains the order-scoped `earning` row with `source_reference = 'catalog:<vendor-order-uuid>'`, and authorized adjustment rows. Its `catalog_settlement_id` connects the earning to `vendor_settlements.id`. The legacy monetary columns use INR rupees. New projections and inputs use integer paise. Aggregate monetary values use decimal strings for exact transport.
- `vendor_settlements` retains cycle, status, currency, gross, deductions, net payable, reference and bank confirmation time. Migration 054 adds `catalog_managed`, `catalog_revision`, `confirmed_payment_paise`, `confirmed_payment_date` and `confirmed_payment_method`. New earning rows store the immutable delivered item snapshot in `vendor_transactions.catalog_earning_snapshot`. Existing rows can lack snapshots or exact confirmation metadata.
- `supplier_invoices.approved_version` is connected through that version’s `supplier_invoice_lines.order_id`. Reconciliation records covered and exact price-matching lines in the audit trail. The invoice approval and invoice reconciliation operations leave earnings and payment amounts intact.
- `audit_logs` remains the append-only financial/operational history. `vendor_verification_commands` provides actor-scoped idempotency for request UUIDs. The existing Vendor and Admin inbox relations carry notifications. The new `catalog-settlement-proofs` Storage bucket holds private Admin payment proof PDFs. There is no second financial ledger.

## Exact RPC contracts

Use a shared Supabase Auth session and named parameters. Seller sends `side: "vendor"` and its own vendor UUID, where applicable. Admin uses the existing administrator role at AAL2 and cannot manage their own supplier. No browser role gains direct finance mutations.

| RPC | Result |
| --- | --- |
| `catalog_settlement_list(side text, supplier uuid default null, from_day date default null, through_day date default null, state text default null, order_search text default '', settlement_search text default '', page_number integer default 1)` | `{count,rows,summary}`. Seller must pass its approved vendor UUID. Admin may pass null for all independently authorized suppliers. |
| `catalog_settlement_statement(target uuid, side text)` | Vendor-scoped statement and payment advice data, described below. `target` is the settlement UUID. |
| `catalog_settlement_preview(supplier uuid, from_day date, through_day date, selected uuid[] default null, page_number integer default 1)` | Admin only. `{count,rows,gross_paise,preview_token}`. Pass null for paged selection candidates and the selected IDs for the final preview. |
| `catalog_settlement_command(target uuid, supplier uuid, side text, operation text, expected_revision integer, request_id uuid, body jsonb default '{}')` | `{id,revision,status}`. Same authenticated actor, request UUID and exact payload return the original result. A stale revision or preview returns `40001`. |
| `catalog_settlement_proof(target uuid)` | Admin only. `{bucket,path}` for the exact recorded proof. Use the same authenticated session to sign for 60 seconds. |

List rows contain `id,vendor_id,vendor_name,status,cycle_start,cycle_end,payable_paise,confirmed_paise,payment_reference`. Results are paged in sets of 25. Dates overlap settlement periods and match unposted fulfilment delivery dates in Asia/Kolkata. Search supports both customer and vendor order references and separately the settlement UUID or payment reference. A status filter controls the rows. Summary continues to show the financial categories across the selected vendor, date and search scope.

Summary contains `eligible_paise,awaiting_paise,processing_paise,confirmed_paise,outstanding_paise,disputed_paise,deductions_paise,historical_confirmations`. Eligible means unposted eligible deliveries. Awaiting means pending or failed payable; processing and disputed are shown separately. Outstanding is the sum of those unpaid balances and excludes unposted estimates. Confirmed is the explicit actual amount recorded by Phase 6. Historical completed settlements with unknown actual amount are counted separately. Deduction totals come from the settlement deduction fields.

Statement response contains the list fields plus `reference,revision,currency,gross_paise,deductions_paise,remaining_paise,bank_confirmed_at,payment_date,payment_method,question_open,allowed_actions,company,vendor_contact,invoices,lines,history`. Currency is INR. `remaining_paise` is null for legacy completed records with missing exact payment metadata. Company fields are `business_name,business_address,support_email` when configured. Lines include `id,type,amount_paise,order_id,order_reference,customer_order_reference,items,snapshot,date,reason`. Snapshot items include `item_id,name,variant,quantity,unit_paise`. Legacy earnings without an item snapshot return an empty item array. Invoice associations contain `id,reference,version,supplier_number,total_paise,covered_agreed_paise,matching_line_paise,covered_lines,invoice_lines`. History includes `id,action,date,status,invoice,reason,actor,proof_available`. Vendor responses hide staff identity, internal payment notes, and bank proof. Shared dispute reasons, resolutions and authorized adjustment reasons are visible as appropriate.

Preview rows carry `order_id,parent_id,order_reference,customer_order_reference,delivered_at,gross_paise,items,invoices`. The preview token binds the selected fulfilment identities and earning snapshots. Use the same selected IDs and returned token in the create request.

## Commands and posting rules

| Action | Allowed party and input |
| --- | --- |
| `create` | Admin. `target:null`, revision 0, `{from_day,through_day,orders,preview_token}`. Optional negative `adjustment_paise`, `adjustment_type` and documented `reason` use the existing adjustment RPC. |
| `processing` | Admin. Pending → processing. |
| `payment` | Admin. Processing → completed with `{amount_paise,payment_date,payment_method,payment_reference,confirmed:true,proof_path?,reason?}`. Supported external methods are `bank_transfer` and `upi`. `reason` stores internal Admin notes. |
| `failed`, `retry` | Admin. Processing → failed with reason, or failed → pending to retry. |
| `question` | Seller or Admin. `{reason}`. An open question holds an unpaid statement in disputed status. Completed settlements retain their confirmed state and payment. |
| `resolve` | Admin. `{reason}` for a dispute or question. Releases unpaid statements to pending. |
| `adjust` | Admin. `{adjustment_type,adjustment_paise,reason}` for pending/disputed. Allowed existing types are `return_adjustment`, `refund_adjustment` and `tax`. Positive or negative amounts follow the existing posting rules. |
| `reconcile` | Admin. `{invoice_id,reason}` for an associated approved invoice version. Records one finding per settlement and approved invoice version. |

Example Seller question.

```ts
const result = await supabase.rpc('catalog_settlement_command', {
  target: settlement.id,
  supplier: vendorId,
  side: 'vendor',
  operation: 'question',
  expected_revision: settlement.revision,
  request_id: operationId,
  body: { reason: 'Please identify the deduction reference on this statement.' },
})
```

For Admin creation, select full fulfilments across the vendor’s completed period. Eligibility uses delivered INR orders and vendor lines, verified customer payment, the return-window delay and applicable return exclusions. The current unique earning key rules out duplicate allocations. The existing one-statement key per vendor and exact period still applies. Unselected eligible fulfilments remain available subject to another permitted period. The transaction locks the vendor and source orders, re-evaluates eligibility and preview data, then posts only the selected order earnings. The matching supplier invoice is evidence for reconciliation, not an eligibility requirement. Adjustments must be explicitly authorized. Current product prices and commission schedules do not enter the calculation.

Payment requires an actual external confirmation for the full net payable, a unique case-insensitive bank reference, a payment date within the supported bounds and an unchanged eligible earning ledger. The date must be on or after the settlement period end and no later than today in Asia/Kolkata. The settlement row lock, revision, unique bank reference and actor-bound replay prevent double recording. No customer payment row or second vendor earning is created. The operation confirms no transfer itself. Zero-payable or partial settlement liquidation needs a separately approved financial design. Partial payments require immutable individual payment records, per-settlement allocations, exact balances, reversals, bank reference uniqueness, and coordinated migration of legacy confirmations.

## Private statements and notifications

Render an authorized settlement statement from the statement RPC and download as CSV or print to PDF locally. For a recorded Phase 6 payment, create payment advice from the same projection, showing exact payment, date, method, reference and remaining balance. Fetch the statement with the current session each time. Files are produced from the scoped response with no public document URL. Treat the statement and advice as settlement records.

Admin can upload optional evidence to `catalog-settlement-proofs/<settlement-uuid>/<auth-uuid>/<random-uuid>.pdf` during processing with `upsert:false`, MIME `application/pdf` and maximum 10 MiB. The payment command verifies storage ownership, presence, metadata and settlement scope. Retry with the same uploaded object path and operation ID. Proof is available to authorized Admin through the locator after confirmation. A failed or abandoned upload can remain unlinked. Browser overwrite and deletion are blocked. Vendor users download payment advice through the scoped statement API.

Seller routes are `/settlements` and `/settlements/<settlement-uuid>`. Creation, payment confirmation, dispute opening/resolution and reconciliation notices use the detail destination. Vendor questions send an Admin inbox link to `/admin/vendors/settlements/<settlement-uuid>`. The ID links to normal role and ownership checks.

## Windows Seller Central checklist

1. Regenerate shared API types after migration 054 on canonical isolated staging. Build the list, seven summary values, status and filters against the list RPC.
2. Show exact expense and payment metadata, covered invoice references, position of each earning, and authorized history from the statement RPC. Use server-provided actions to offer only a question to an eligible Vendor.
3. Build CSV or printable statement and payment advice from the scoped response. Escape CSV formula prefixes and omit internal notes, payment proof and customer personal data.
4. Support retry by saving the command key for its exact payload. Reload the latest revision after a conflict. Open notification links through the authorized detail API.
5. Verify two vendor tenants, AAL1/AAL2, paid/refunded order regressions, shared private proof Storage, concurrent payment attempts and actual approved invoice linkage. Check that older legacy settlements preserve their known payment references and distinguish missing exact metadata.

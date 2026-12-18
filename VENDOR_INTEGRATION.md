# Factory1800 Admin and Seller Central

The linked Supabase project ref is `xfrrpvwaenbagwdguxbn`. Admin and Seller Central use the same database and Auth project. Use the matching project URL and publishable key in browser clients. Keep service-role and payment-provider credentials on their respective servers. The separate Seller Central repository needs the client changes below.

## Vendor authorization

An operational seller session requires an Auth user mapped to the owning vendor through `vendor_users.user_id` and `vendor_users.vendor_id`, with `vendors.status = 'approved'`. Migration 047 adds that requirement to catalogue assignment reads and the assignment projection. Restrictive RLS policies also narrow reads and permitted writes for seller listings and their child records, orders and their child records, return cases, settlements and transactions. Existing Seller policies must still grant the operation. Direct writes to return cases, finance rows and stock movement history are reserved to trusted operations. AAL2 Admin RPCs check the existing Admin role and enforce independent review where the target vendor is supplied.

`pending_verification`, `suspended` and `rejected` accounts cannot perform these operations. The same approval predicate excludes `draft` and `under_review`. Membership remains available for the existing onboarding, evidence and support contracts. The verified 028 evidence policy permits uploads by own members in `draft`, `pending_verification`, `rejected` and `approved`, subject to the existing evidence and object path guards. Suspension and review continue to lock evidence writes. Vendor inbox ownership remains a separate membership contract. The canonical Seller baseline still needs isolated verification for onboarding/support and any legacy RPCs maintained outside this repository. [047](supabase/migrations/202612170047_vendor_operational_authorization.sql) · [028](supabase/migrations/202612110028_vendor_category_verification.sql)

## Catalogue assignments and inventory

- `catalog_vendor_assignments` is new. `id uuid` is its primary key. `product_id uuid` references `products.id`, and `vendor_id uuid` references `vendors.id`. A partial unique index permits one row with `ended_at is null` per product. All active variants of that product use this supplier.
- The assignment stores `supply_price_paise integer`, optional `proposed_price_paise integer`, `preparation_days integer`, `customization_available boolean`, nullable `confirmed_at timestamptz`, `assigned_by uuid` referencing `auth.users.id`, `created_at timestamptz`, and nullable `ended_at timestamptz`. The source is Admin and is recorded with internal notes in `audit_logs`. Supply prices are integer paise. Customer retail and comparison prices still come from `product_variants.selling_price_paise` and `original_price_paise`.
- Eligibility requires `vendors.status = 'approved'` and an approved `vendor_categories` row for the exact linked catalogue category. The existing category review blockers still apply, including verification and document expiry. An administrator requires AAL2 and cannot manage their own supplier account.
- Admin can assign a batch of up to 100 selected products to one eligible vendor. The batch is transactional and each row has its own price, preparation time, notes, and expected current assignment ID. Reassignment closes the previous row and creates a new row. The previous row remains linked to confirmed order items. Removing an assignment clears future saleable stock. Internal stock can then be managed using the existing inventory workflow.
- `inventory.variant_id uuid` is the primary key and references `product_variants.id`. Use the existing `quantity_on_hand integer`, `quantity_reserved integer`, and `reorder_level integer` fields. Available quantity is on-hand minus reserved. A new assignment begins with zero saleable units. Seller confirmation supplies the currently available quantity for **every active variant**, excluding units already reserved. Use `inventory_transactions` for the stock audit. The catalogue and cart check routing eligibility in addition to stock.
- `vendor_products`, `vendor_product_variants`, and `vendor_inventory_movements` remain the separate seller listing and moderation workflow. An Admin assignment does not require a duplicate seller listing.

### Assignment RPCs

| Function | Arguments | Result |
| --- | --- | --- |
| `admin_catalog_vendor_choices` | `product_ids uuid[], search text = ''` | First 50 eligible matches with `id uuid, store_name text` |
| `admin_catalog_assignment_state` | `product_ids uuid[]` | JSON assignment rows with vendor name and internal notes. One product includes history |
| `admin_catalog_assignment_filter` | `mode text, supplier uuid, search text, publication text, page_number integer` | JSON with `ids` and `count`. Modes are `all`, `assigned`, and `unassigned` |
| `admin_catalog_assignment_vendors` | None | Current suppliers as `id uuid, store_name text` |
| `admin_save_catalog_assignments` | `supplier uuid, assignments jsonb` | Void. Items contain `product_id`, `expected_assignment_id`, `supply_price_paise`, `preparation_days`, `customization_available`, `notes` |
| `admin_end_catalog_assignment` | `assignment uuid, reason text` | Void |
| `admin_review_catalog_supply_price` | `assignment uuid, proposal integer, approved boolean` | Void. Approval applies to future orders |
| `catalog_assignment_products` | `assignment_ids uuid[]` | JSON with assignment ID, product ID, product name, category, image path, and active variants. Variants contain ID, SKU, title, retail price and available stock |
| `confirm_catalog_assignment` | `assignment uuid, quantities jsonb` | SQL `void`. Initial confirmation and ongoing available-stock replacement |
| `propose_catalog_supply_price` | `assignment uuid, price_paise integer` | Void. Records a proposal and notifies Admin |
| `catalog_vendor_manages_stock` | `variant uuid` | Boolean |

### Inventory write contract

| Stock model | Authorized operation | Validation and effects |
| --- | --- | --- |
| Factory1800-assigned catalogue product | `confirm_catalog_assignment(assignment uuid, quantities jsonb) → void` | Sets absolute available stock for all active variants. Use the same RPC to edit stock after confirmation. |
| Seller-created listing | `adjust_vendor_product_stock(target_product uuid, quantity_change integer, adjustment_reason text) → void` | Approved owning member. Applies a nonzero integer delta to `vendor_products.available_quantity` with a nonblank trimmed reason. Rejects negative results and rolls back on integer overflow. Inserts `vendor_inventory_movements(product_id, quantity_delta, reason, created_by)`. The function targets the listing ID, has no variant argument and has no listing approval-state predicate. The seller listing and draft variant forms retain their existing editability controls. |
| Staff correction on a seller-created listing | `admin_adjust_vendor_inventory(target uuid, delta integer, reason text) → integer` | Independent AAL2 Admin. Locks vendor and listing, rejects archived listing, zero delta, invalid result outside 0–2,147,483,647, or a blank or over-2,000-character reason. Writes a movement and audit record. |
| Factory1800-owned variant | `adjust_inventory(p_variant_id uuid, p_delta integer, p_reason text, p_type text = 'adjustment') → inventory` | Authorized staff path. Rejects active supplier-managed variants. Result must be nonnegative and at least the existing reservation. |

Seller-created listing availability and editable draft variant quantities are separate from storefront `inventory`. The checked-in Seller stock RPC has no corresponding checkout reservation or catalogue link. Storefront reservations belong to the catalogue variant and survive stock confirmation. Do not use listing stock changes to update storefront availability. [023](supabase/migrations/202612110023_vendor_admin_verification.sql#L244) · [024](supabase/migrations/202612110024_vendor_admin_operations.sql#L205) · [039](supabase/migrations/202612160039_catalog_vendor_assignments.sql#L175)

#### Ongoing stock for a Factory1800 assignment

Call `public.confirm_catalog_assignment(assignment uuid, quantities jsonb)` with the **assignment ID** and a nonempty JSON array containing exactly one `{"variant_id":"<uuid>","available":4}` for every active variant on its product. Variant IDs must be unique. Send each available quantity as a whole-number JSON value from 0 through 10,000,000, inclusive. A successful call returns SQL `void` with no stock payload. Check the RPC error and reload `catalog_assignment_products` for current availability.

- The authenticated caller must belong to the assignment's vendor. The vendor must be approved and eligible for the product's exact catalogue category under the current verification and evidence rules. The assignment must have `ended_at IS NULL` and the product must be non-archived. The first successful call sets `confirmed_at` and notifies Admin. Later calls update availability through the same checks without setting a new confirmation timestamp or sending another confirmation notice.
- `available` is an **absolute count of saleable units**, excluding reservations. The RPC locks the product, rechecks the assignment, then locks the inventory rows while processing variants in UUID order. In one transaction it sets each `quantity_on_hand` to `quantity_reserved + requested_available`. Checkout locks the same inventory rows and checks availability before reserving. Each save replaces the full set of quantities. Refresh the active variant list and availability before editing to avoid submitting stale values.
- Each changed variant writes an `inventory_transactions` row with `transaction_type = 'adjustment'`, `reference_type = 'vendor_assignment'`, signed `quantity_delta`, and `created_by` from Auth. The fixed note is `Vendor confirmed available stock`. An unchanged quantity produces no adjustment row. The RPC accepts no caller-supplied reason or price fields. Retail, agreed supply and proposed supply prices have separate write paths. The low-level stock setter is internal and staff `adjust_inventory` rejects supplier-managed stock.
- An existing assignment that fails ownership, active-assignment, approval or eligibility checks returns `42501` (`Assignment unavailable`). An unknown assignment returns `P0002`. Missing or duplicate variants, foreign or inactive variants, and missing or out-of-bounds availability raise validation errors. Invalid integer or UUID input can return PostgreSQL conversion errors such as `22P02` or `22003`. The transaction rolls back on validation or write failure. [Assignment and inventory functions](supabase/migrations/202612160039_catalog_vendor_assignments.sql#L65) · [Checkout reservation](supabase/migrations/202612160040_catalog_vendor_fulfilment.sql#L161)

The local concurrency regression verified both lock orders on separate PostgreSQL sessions. Checkout first reserved three units and the stock save left four available. Stock save first reduced availability to two and a competing four-unit checkout failed with `one_or_more_items_unavailable`. The test checked the final audit rows and both prices. The authorization suite also rejected a missing identity, a foreign assignment or variant, a superseded assignment, unapproved vendors, and invalid quantities. The database used a modeled Seller Central baseline. [Concurrency test](supabase/tests/catalog_inventory_concurrency.sql) · [Authorization test](supabase/tests/catalog_vendor_operations.test.sql)

## Checkout, fulfilment and customer tracking

- The existing customer `orders.id uuid` is the parent. `order_items.order_id uuid` references it, and `order_items` retains product, variant, SKU, quantity, selling price, line discount, tax-independent line total, and product and image snapshots. New nullable fields are `cancelled_at timestamptz` and `cancellation_reason text`.
- `vendor_orders` is reused. The new `catalog_order_id uuid` references `orders.id`. A partial unique index permits one fulfilment per vendor per linked parent. Seller order number and source reference are both the parent’s readable order number. Customer address, contact and internal retail margin are omitted from the new vendor fulfilments.
- `vendor_order_items` is reused. `vendor_order_id uuid` still references `vendor_orders.id`. New fields are `catalog_order_item_id uuid unique` referencing `order_items.id`, `catalog_assignment_id uuid` referencing `catalog_vendor_assignments.id`, and `supply_price_paise integer`. Existing `quantity integer`, `unit_price numeric(14,2)`, and `vendor_earnings numeric(14,2)` store units, supply price in rupees, and extended supply price in rupees. `vendor_product_id` can be null. Use the allotted catalogue item fields or image snapshot for display.
- `create-order` remains the authenticated Edge endpoint. It calls `create_order(shipping_address jsonb, idempotency_key text, coupon_code text, billing_address jsonb, p_delivery_method text, p_payment_method text, p_bundle_id uuid)`. The checkout database transaction validates COD, locks and reserves stock, writes the customer order and its items, and groups vendor fulfilments. It creates vendor notifications and history once. Unassigned products continue through internal fulfilment.
- This checkout path supports authorized COD. The existing catalogue RPC still rejects online payments. A future payment backend must verify the gateway event, amounts, currency, idempotency, order ownership, and stock before finalizing the paid order in the same database transaction. The internal `allocate_catalog_vendor_orders(uuid)` is deliberately unavailable to browser sessions.
- `vendor_orders.status` is existing checked text. `new` is pending acceptance, `accepted` is accepted, `processing` is preparing, `ready_to_ship` is ready for Factory1800 pickup, and `shipped`, `delivered`, `cancelled`, `returned` are terminal or post-dispatch milestones. The deployed schema also accepts legacy `packed` and `rejected`. Payment text is `pending`, `authorised`, `paid`, `refunded`, or `failed`. A partial customer refund retains the vendor payment display state `paid` and is tracked on the customer side.
- `vendor_order_status_history` records (vendor order ID, previous and next status, timestamp, actor and note). One vendor’s milestone alone cannot ship or deliver the parent. The existing Admin parent transition remains the final control and checks every linked group. A full cancellation uses the existing parent flow. Pending, unshipped COD orders can cancel a whole line while keeping other lines. Paid or dispatched exceptions use returns and refund handling.
- An authorized operator can reassign a pre-pickup line only to the product’s different, currently confirmed vendor, with available stock and a mandatory reason. This is an explicit exception. It retains the previous allocation and supply price in restricted audit history and leaves the customer’s line price intact. Catalogue reassignment alone never moves a confirmed order.
- `vendor_shipments` remains the per-fulfilment logistics table. The new fields are `pickup_scheduled_at timestamptz`, `picked_up_at timestamptz`, `package_details text`, `inspection_result text` in `passed` or `failed`, and `inspection_details jsonb`. The vendor pickup address comes from `vendor_addresses.address_type='pickup'`. The managed parcel uses `fulfilment_type='factory1800'`. Existing shipment statuses are `pending`, `label_created`, `pickup_requested`, `dispatched`, `in_transit`, `delivered`, `failed`, and `returned`. Failed inspection blocks dispatch and records correction instructions. Inspection photos are private `return-attachments` objects and their paths are logged in restricted Admin audit records. Factory1800 records courier information and tracking.
- `track_my_order(p_order_number text)` still returns the buyer’s `order`, `history`, and legacy `shipments`. It adds `vendor_shipments` with `id uuid`, `courier text`, `tracking_number text`, `tracking_url text`, `status text`, and `expected_delivery_at timestamptz`. The client should render every parcel and keep the parent timeline independent. `my_catalog_order_shipments(target uuid)` returns the same parcel projection with ownership enforced by the server.

### Fulfilment RPCs

| Function | Arguments | Result or action |
| --- | --- | --- |
| `catalog_vendor_status_change` | `target uuid, next_status text, note text = null` | Void. Vendor actions are `accepted`, `processing`, and `ready_to_ship` on owned fulfilments. Dispatch and delivery are Admin operations |
| `catalog_vendor_order_message` | `target uuid, event text, note text = null` | Void. Admin can send `reminder`. A member can report `stock_unavailable` or `preparation_delay`. One message per event, order and rolling day |
| `admin_catalog_order_allocations` | `parent uuid` | JSON groups with vendor name, status, earnings and item snapshots |
| `admin_catalog_vendor_pickup` | `target uuid` | JSON with parent ID, pickup address, managed shipment and private invoice identifiers |
| `admin_catalog_vendor_logistics` | `target uuid, operation text, payload jsonb` | Void. `schedule` uses `scheduled_at` and `package_details`. `handover` needs no payload. `inspection` uses condition, result, five verification flags, optional photos, and failure instructions. `dispatch` uses courier, tracking number, optional HTTPS link and expected delivery |
| `admin_dispatch_consolidated_catalog_order` | `parent uuid, fulfilments uuid[], payload jsonb` | Void. Applies one courier and tracking reference to selected, inspected fulfilments of the same parent |
| `admin_cancel_catalog_order_line` | `target uuid, reason text` | Void. Target is the customer order item |
| `admin_reassign_catalog_order_line` | `target uuid, reason text` | Destination vendor order UUID |

## Individual Custom Studio requests

The existing Custom Studio workflow remains the source of truth for individual customization. New drafts default to quantity one. Ordinary catalogue checkout bypasses this workflow.

- `customisation_requests.id uuid` links the customer, selected category and optional catalogue variant. Draft and submitted records hold specifications, measurements, preferences and requested delivery. `customisation_attachments` and the existing signed document access enforce private file access.
- `customisation_vendor_assignments.id uuid` links the request and `vendors.id`. Assignments move through `invited`, `accepted`, `declined`, `quoted`, `selected`, `not_selected`, or `withdrawn`. Only explicitly shared measurements and references are exposed.
- `customisation_vendor_quotations` and `customisation_vendor_quotation_items` hold supplier quote versions and costing. `customisation_quotations` and `customisation_quotation_items` are separate customer documents. Customer quote statuses are `draft`, `sent`, `accepted`, `rejected`, `revision_requested`, `superseded`, and `withdrawn`.
- The existing `studio_assignment_action(target uuid, operation text, payload jsonb)`, `customisation_workflow_action(target uuid, operation text, payload jsonb)`, and Studio commerce functions manage assignments, quotations, verified payment and confirmation. `customisation_production_orders` is the resulting custom order queue and remains separate from the regular checkout tables. Preserve these RPCs and payloads from migrations 030–033 and 036. The Seller Central Custom Requests and Custom Orders views should integrate with these records or link to the existing Seller Studio screens.
- `product_customisation_settings.fixed_customer_price_paise bigint` is an explicitly configured pre-tax price for one customized product. It remains separate from the indicative additional price. After staff review, `admin_studio_configured_price(target uuid)` previews that price and `admin_send_studio_configured_price(target uuid, expected_unit_price_paise bigint)` sends it for confirmation. `customisation_quotations.pricing_basis text` distinguishes `configured` from `quoted`. The existing record preserves the accepted price, design and payment gates without requiring negotiation.
- For a configured-price request, `admin_select_studio_agreed_supplier(target uuid, assignment uuid, agreed_supply_paise bigint, production_days integer, agreement text)` selects a qualified supplier who already accepted the invitation. Admin records the independently agreed supply cost and its reference using the existing internal price snapshot. This cost stays separate from the customer confirmation. When the cost is unknown, the existing vendor quotation process remains available.

## Returns, expenses, payments and settlements

- `return_requests` keeps the customer request and private attachments. Existing statuses are `requested`, `approved`, `rejected`, `received`, `completed`, `cancelled`. `vendor_return_cases.catalog_return_request_id uuid` references that request. A unique index allows one vendor case per request and vendor order item. Existing vendor statuses are `requested`, `vendor_review`, `approved`, `rejected`, `picked_up`, `received`, `inspected`, `refund_pending`, and `closed`. The vendor receives a case summary, without the buyer’s attachments. A vendor response is advisory. Vendor liability or deductions require an explicit finance decision.
- Return pickup fields on `return_requests` are `reverse_carrier text`, `reverse_tracking_reference text`, `reverse_scheduled_at timestamptz`, and `reverse_picked_up_at timestamptz`. `admin_catalog_return_pickup(target uuid, operation text, carrier text = null, tracking_reference text = null, pickup_at timestamptz = null)` schedules pickup or records collection on an approved return.
- `request_return(uuid,text,text,text,text[])` verifies buyer ownership, delivery, the return window, and authorised private attachment paths. `review_return(uuid,text,text)` records controlled decisions. `catalog_vendor_return_response(target uuid,response text)` lets an approved vendor respond to an owned request. `admin_catalog_return_cases(target uuid)` returns linked cases.
- `admin_record_catalog_cod_collection(target uuid, receipt text)` records a verified COD collection for a delivered order in `payments`, with a unique receipt. `admin_record_catalog_refund(target uuid, amount_paise integer, refund_reference text)` records a completed external refund in `refunds`, uses the return ID as the idempotency key and caps it at verified collections. It does not execute a transfer.
- `vendor_transactions.catalog_settlement_id uuid` references `vendor_settlements.id`. The existing unique (vendor, transaction type, source reference) prevents the same order earnings from being settled twice. `vendor_settlements.payment_reference text` and `bank_confirmed_at timestamptz` record actual bank confirmation. Stored statuses are `pending`, `processing`, `completed`, `failed`, and `disputed`. The Admin maps these to eligible, processing, paid, failed, and on hold. Vendor payables use the original supply amounts with explicit approved adjustments. Shipping and marketing charges do not reduce vendor earnings automatically.
- `vendor_orders.vendor_invoice_number text`, `vendor_invoice_path text`, and `vendor_invoice_received_at timestamptz` archive supplier-provided PDF invoices. Per-vendor invoice numbers are unique. Seller Central displays the number and received date from its own orders and requests the PDF through [the signed download endpoint](#signed-supplier-invoice-download). Use `vendor_invoice_identity` for supplier GST identity. Buyer invoices have their own issuance path.
- `catalog_order_expenses` is new. Its primary key is `(order_id uuid,basis text)`. The order FK references `orders.id`. Basis is `estimated` or `actual`. The six nonnegative integer paise columns are `shipping_paise`, `marketing_paise`, `packaging_paise`, `processing_paise`, `internal_supply_paise`, and `other_paise`. `updated_at timestamptz` and `updated_by uuid` record the save. Reports combine paid sales, discounts, captured supply costs, recorded refunds and expenses. A contribution figure is available when all orders in the selected range have the chosen expense basis.

| Finance RPC | Arguments |
| --- | --- |
| `admin_build_catalog_vendor_settlement` | `supplier uuid, period_start date, period_end date` |
| `admin_catalog_vendor_settlement_state` | `target uuid, next_status text, reference text = null` |
| `admin_catalog_settlement_statement` | `target uuid` |
| `admin_add_catalog_settlement_adjustment` | `target uuid, adjustment_type text, signed_paise integer, reason text, request_id uuid` |
| `admin_record_catalog_vendor_invoice` | `target uuid, invoice_number text, attachment text, correction_reason text = null` |
| `admin_save_catalog_order_expenses` | `target uuid, cost_basis text, amounts jsonb` |
| `admin_catalog_contribution` | `period_start date, period_end date, cost_basis text` |
| `admin_catalog_operations_summary` | None |

`vendor_settlement_cycle_days` uses the existing integer website-setting reader with a seven-day default. `return_window_days` supplies the waiting period and return eligibility. Finance staff must reconcile the period and verify bank payment before selecting paid. Settlement and refund screens record transfers performed outside this application.

### Return response and private invoice access

`catalog_vendor_return_response(target uuid, response text) → void` accepts the **vendor case UUID**, not the customer return request UUID. An authenticated member of the case’s approved vendor can submit or replace the advisory recommendation in `requested` or `vendor_review`. The trimmed response must be 3–2,000 characters. A valid first response moves the case to `vendor_review`. An identical trimmed replacement returns without another audit entry or notice. The decision remains with Admin.

| Condition | Current error |
| --- | --- |
| Blank, null, under 3 or over 2,000 after trimming | `P0001` · `Enter a response` |
| Case UUID missing or not linked to a catalogue return | `P0002` · no row from `SELECT INTO STRICT` |
| Wrong vendor or vendor is not approved | `42501` · `Return case unavailable` |
| Case already reviewed or otherwise outside response states | `P0001` · `Return case has already been reviewed` |

#### Signed supplier invoice download

Call authenticated `POST /functions/v1/vendor-catalog-invoice` with JSON `{"vendor_order_id":"<vendor_orders.id UUID>"}`. Send only that field. On success, HTTP `200` returns `{"signed_url":"<temporary URL>","expires_in":60}` with `Cache-Control: private, no-store`. Open the URL immediately. It downloads as `supplier-invoice.pdf`. A newly signed URL is required after expiry. [Endpoint](supabase/functions/vendor-catalog-invoice/index.ts)

| HTTP status | Meaning |
| --- | --- |
| `400` | Malformed JSON, missing or invalid UUID, or extra fields |
| `401` | Missing or invalid Auth session |
| `404` | Same `Invoice unavailable` response for a foreign or missing order, unapproved vendor, missing catalogue link, or unavailable PDF |
| `405` | Method other than POST or CORS OPTIONS |
| `503` | Authentication service, database, or Storage signing failure |

The Edge Function verifies the bearer token with Supabase Auth. Its server-only `vendor_catalog_invoice_path(target uuid, actor uuid)` RPC resolves a path only for an approved member of the linked catalogue order’s vendor, with an archived PDF object and PDF metadata in private `return-attachments`. The function signs that stored path with the runtime service role. Use only the publishable key and the current vendor session in the browser. The URL is a bearer link until expiry. [Migration 048](supabase/migrations/202612170048_vendor_catalog_invoice_download.sql) · [Storage signed URLs](https://supabase.com/docs/guides/storage/serving/downloads)

```ts
const { data, error } = await supabase.functions.invoke('vendor-catalog-invoice', {
  body: { vendor_order_id: vendorOrderId },
})
if (error) throw error
window.location.assign(data.signed_url)
```

### Vendor notification permissions

Select `id,vendor_id,title,body,created_at,destination,read_at` from `vendor_notifications` with the current Vendor filter. Migration 040 grants only `UPDATE(read_at)`. Member RLS scopes reads and updates, including for a non-approved member. Mark one notice with its ID or all unread notices using the current Vendor filter and `read_at IS NULL`. Send an ISO timestamp to mark read or null for an individual unread action. Safely handle unknown or absent destinations. Studio's per-user inbox uses `notifications` and `mark_notification_read(notification_id uuid)`. [C6F notification and cutover contract](FACTORY1800_PHASE8C_C6F_SELLER_CUTOVER_CONTRACT.md#vendor-inbox)

## Seller Central implementation checklist

1. Under **Assigned Products**, select active `catalog_vendor_assignments` by the current vendor ID. Display details from `catalog_assignment_products`. Offer **Confirm availability** before confirmation and **Edit available stock** afterward. Both actions send all active variant quantities through `confirm_catalog_assignment`. Expose the separate price proposal action.
2. Under **Orders**, use the scoped `vendor_fulfilment_list` RPC introduced by migration 056. Use the existing transition RPC, including **Ready for pickup** for `ready_to_ship`. Dispatch remains a Factory1800 action. Verify the Windows client transition before migration 057 restricts the direct order and shipment projections.
3. Use the existing Studio assignment and production modules for customized requests, versioned private quotes and confirmed custom orders. Use `vendor_return_cases`, `vendor_transactions` and `vendor_settlements` for the linked regular operations.
4. The existing `vendor_notifications` table adds nullable `destination text`. Map known destinations to Seller Central routes. Retain `read_at timestamptz` for read/unread. Members may update only `read_at` on their own inbox rows. Admin notifications use the existing `notifications` table and `mark_notification_read(uuid)`.
5. Migration 047 requires approved ownership for the covered operational reads. The catalogue assignment policy permits approved owning members and AAL2 Admin. Legacy baseline policies still need end-to-end verification. Customer data and financial actions go through the server checks. Vendor/browser clients never use service-role keys.
6. Query after mutations and when a page regains focus. Poll operational queues if needed. These migrations do not require or add Realtime publication entries. If Realtime is enabled later, the affected tables and per-vendor filters must be reviewed explicitly.
7. Under **Invoices**, keep the existing archive metadata and add a download action invoking `vendor-catalog-invoice` with the row’s `vendor_orders.id`. The action requires migration 048 and the Edge Function on the same environment.

```ts
const assigned = await supabase.from('catalog_vendor_assignments')
  .select('id,product_id,supply_price_paise,preparation_days,confirmed_at')
  .eq('vendor_id', vendorId).is('ended_at', null)

if (assigned.error) throw assigned.error
const catalogue = await supabase.rpc('catalog_assignment_products', {
  assignment_ids: assigned.data.map(row => row.id),
})

const stockSave = await supabase.rpc('confirm_catalog_assignment', {
  assignment: assignmentId,
  quantities: activeVariants.map(variant => ({
    variant_id: variant.id,
    available: variant.saleableUnits,
  })),
})
if (stockSave.error) throw stockSave.error
// Reload catalog_assignment_products for this assignment after a successful save.

await supabase.rpc('catalog_vendor_status_change', {
  target: vendorOrderId,
  next_status: 'ready_to_ship',
})

await supabase.from('vendor_notifications')
  .update({ read_at: new Date().toISOString() }).eq('id', notificationId)
```

Generate shared database types from the migrated **staging** project using `supabase gen types typescript --project-id <staging-project-ref> --schema public`. Keep the Seller Central build aligned with the staging schema.

## Admin entry points and source files

| Operation | Admin route | Source |
| --- | --- | --- |
| Product selection and vendor assignment | `/admin/products`, `/admin/vendors/assignments` | `AdminProducts.tsx`, `CatalogAssignmentDialog.tsx`, `catalogVendors.ts` |
| Customer orders and vendor allocation | `/admin/orders/:id`, `/admin/vendors/orders/:id` | `AdminOrders.tsx`, `VendorOperationalDetail.tsx`, `CatalogFulfilment.tsx` |
| Returns, payments and invoices | `/admin/returns`, `/admin/payments`, `/admin/vendors/vendor-invoices` | `AdminWorkspace.tsx`, `CatalogReturnDetail.tsx`, `CatalogFulfilment.tsx` |
| Settlement, transactions and contribution | `/admin/vendors/settlements`, `/admin/vendors/transactions`, `/admin/reports` | `CatalogSettlement.tsx`, `CatalogOrderFinance.tsx`, `AdminReports.tsx` |
| Customer tracking and Custom Studio | `/track-order`, `/account`, `/admin/custom-studio/requests/:id` | `TrackOrder.tsx`, `Account.tsx`, `QuotePanel.tsx`, `AdminManufacturing.tsx` |

## Deployment and rollback

1. Use an isolated stack with the canonical Seller Central baseline, the storefront migrations through 038, suitable dummy Auth users, and private vendor-document storage. The Seller Central baseline tables predate the Admin repo’s migrations. A blank Admin-only database is insufficient.
2. Apply the following additive migrations in order. Review the pending migration list before using `supabase db push` against any deployment target.

   - `202612160039_catalog_vendor_assignments.sql`
   - `202612160040_catalog_vendor_fulfilment.sql`
   - `202612160041_catalog_vendor_finance.sql`
   - `202612160042_catalog_order_exceptions.sql`
   - `202612160043_catalog_returns.sql`
   - `202612160044_catalog_contribution.sql`
   - `202612160045_studio_configured_price.sql`
   - `202612170046_studio_notification_roles.sql`
   - `202612170047_vendor_operational_authorization.sql`
   - `202612170048_vendor_catalog_invoice_download.sql`

3. Run `supabase/tests/catalog_vendor_operations.test.sql` and `supabase/tests/studio_configured_price.test.sql` using `psql -v ON_ERROR_STOP=1` against the disposable database only. Those suites roll back their fixture transactions. Run `supabase/tests/catalog_inventory_concurrency.sql` with `psql -X -v ON_ERROR_STOP=1 -h <local-socket-dir> -d <disposable-db> -f supabase/tests/catalog_inventory_concurrency.sql`. The concurrency test uses `dblink` and commits fixtures for the separate sessions. Drop the disposable database afterward. Run the linked repository’s Admin and Seller Central browser suites using isolated accounts. Confirm one internal order, one single-supplier order, one multi-supplier order, a multi-quantity purchase, a changed assignment, and an edit after confirmation.
4. In isolated staging, serve `vendor-catalog-invoice` after applying 048 and verify actual private PDF download and expiry before enabling the Seller Central action. Serve the current `customisation-quotation-pdf` function for configured-price labels. The existing checkout Edge Function calls the updated RPC. For a separate storefront, keep its idempotency key stable across retries, consume the updated catalogue availability, display cancelled lines, and render `vendor_shipments` in tracking.
5. For an application rollback, redeploy the earlier build and retain the additive database changes. Pause creation of new assignments if the old Admin UI cannot operate on them. Keep the allocation RPC path and order protections in place for existing marketplace orders.
6. For a database rollback before live use, restore the reviewed staging snapshot or apply an inverse migration reviewed against the exact deployed function definitions and prior grants. After fulfilments or settlements exist, keep their foreign keys, snapshots, and audit rows. Use a forward corrective migration. Keep pre-allocation checkout disabled while saleable vendor stock remains active. Retain every relation containing order or payout history.

## Verification and limits

The Phase 14C corrections were tested in disposable SQL models with current role fixtures and modeled Seller Core policies. The catalogue suite passed 35 reported checks and the five Studio suites passed 30 reported check groups. The Seller Central application was not deployed or modified. An actual hosted staging checkout with the separate Seller Central application is still needed. Catalogue online payment, automated carrier handoff, automatic payouts and provider refund execution need integrations. Factory1800 operators can already record confirmed results. Separate and consolidated parcel tracking are implemented. Supplier-to-customer tax invoice issuance still requires the actual seller’s invoicing workflow. The Admin stores the supplier invoices it receives.

## Phase 2 catalogue source and inventory addendum

Use the [Phase 2 Vendor contract](FACTORY1800_PHASE2_VENDOR_CONTRACT.md) for the source-link RPCs, supplier-visible history, Vendor submission list/read scope, and the recommended reasoned per-variant stock adjustment. `confirm_catalog_assignment` retains its existing full-set behavior for older clients and initial confirmation. Upgraded Seller Central clients use the new delta RPC for ongoing changes. The [implementation report](FACTORY1800_PHASE2_IMPLEMENTATION_REPORT.md) records migration and validation status.

## Phase 3 commercial supplier quotation addendum

Use the [Phase 3 Vendor contract](FACTORY1800_PHASE3_VENDOR_CONTRACT.md) for the distinct bilateral catalogue negotiation workflow, immutable sent versions, confirmation requirements, and scoped document rendering. Keep Custom Studio supplier and customer quotations on their previous contracts. The [Phase 3 implementation report](FACTORY1800_PHASE3_IMPLEMENTATION_REPORT.md) records local validation and the outstanding shared release gate.

## Phase 4 category expansion, onboarding and private verification

Use the [Phase 4 Vendor contract](FACTORY1800_PHASE4_VENDOR_CONTRACT.md) for the post-approval category request API, version and decision history, onboarding submission and account status, and private document registration and replacement. Expansion approval writes the existing exact `vendor_categories` grant. Initial category selection and legacy review remain available. Seller notification destinations are `/category-requests/:id`, `/documents?document=:id` and `/onboarding`. The [Phase 4 implementation report](FACTORY1800_PHASE4_IMPLEMENTATION_REPORT.md) records verification and release dependencies.

## Phase 5 supplier invoices

Use the [Phase 5 Vendor contract](FACTORY1800_PHASE5_VENDOR_CONTRACT.md) for the structured received-invoice workflow, complete-line eligibility, immutable versions, private originals and read-only earning reconciliation. Seller routes are `/invoices` and `/invoices/:id`. Legacy order-slot downloads retain their order UUID and existing Edge Function. The [Phase 5 implementation report](FACTORY1800_PHASE5_IMPLEMENTATION_REPORT.md) records validation, migration gates and the outstanding authority for supplier invoice issuance.

## Phase 6 vendor settlements and payment reconciliation

Use the [Phase 6 Vendor contract](FACTORY1800_PHASE6_VENDOR_CONTRACT.md) for scoped statements, exact balances, confirmed payment advice, invoice reconciliation and Vendor disputes. The Seller entry points are `/settlements` and `/settlements/:id`. The [Phase 6 implementation report](FACTORY1800_PHASE6_IMPLEMENTATION_REPORT.md) records local validation and outstanding shared staging checks.

## Phase 7 Vendor Support

Use the [Phase 7 Vendor contract](FACTORY1800_PHASE7_VENDOR_CONTRACT.md) for `/support`, `/support/new` and `/support/:ticketId`. It defines the authorized ticket and reply commands, status and read-state rules, private attachment signing, business record links and inbox destinations. Members can reach support while their account is pending, rejected or suspended. The [Phase 7 implementation report](FACTORY1800_PHASE7_IMPLEMENTATION_REPORT.md) records the local validation and shared staging gates.


## Phase 8C-1B shared backend security

Use the [Phase 8C Seller security contract](FACTORY1800_PHASE8C_SECURITY_VENDOR_CONTRACT.md) for fulfilment reads, masked banking, write-only account maintenance and verification signing. The Phase 8C contract supersedes earlier browser table and document locator examples for these areas. Onboarding progress, private uploads, document registration and support keep their scoped workflow commands.

Deploy migration 056 and its service prerequisites first, then switch both clients. Apply restrictive migration 057 in a separate agreed cutover after client and role acceptance. A single unattended push would skip that coordination. The [implementation report](FACTORY1800_PHASE8C_SECURITY_IMPLEMENTATION_REPORT.md) records reproduced access, test evidence and the open staging dependencies.

## Phase 8C-2A Vendor dashboard

Use the [Seller dashboard KPI contract](FACTORY1800_PHASE8C_DASHBOARD_VENDOR_CONTRACT.md) for migration 058 and `vendor_dashboard_summary(target, start_day, end_day)`. Approved members get complete owned counters, IST period events and the canonical Phase 6 balance summary. Keep scoped order and finance RPCs for drill-down. The [implementation report](FACTORY1800_PHASE8C_DASHBOARD_IMPLEMENTATION_REPORT.md) records the Admin metric definitions, tested destinations and staged rollout requirements. The 056/057 permission cutover retains its separate sequence.


## Phase 8C-C6F Admin and Seller security reconciliation

Use the [final Seller cutover contract](FACTORY1800_PHASE8C_C6F_SELLER_CUTOVER_CONTRACT.md) and [dependency matrix](FACTORY1800_PHASE8C_C6F_DEPENDENCY_MATRIX.md) for the exact notification, profile, membership, settlement and assignment queries. [Migration 057](supabase/migrations/202612180057_vendor_security_browser_cutover.sql) is authoritative. A [byte-identical review copy](handover/phase8c-c6f/202612180057_vendor_security_browser_cutover.reference.sql) is available for the Windows team and stays outside migration execution.

Existing contracts cover the projection and read-path transition. Migration 059 resolves the rejected core profile RLS gap locally; verify the canonical staging policies before enabling it. Approved core profile editing needs an explicit business decision and authorized workflow if self-service is required. Reconcile 048–055, verify 056 and its Vault/signers, stage 058, and keep 057 as a separate coordinated cutover after both clients pass staging. [Admin reconciliation and backend acceptance criteria](FACTORY1800_PHASE8C_C6F_ADMIN_CONTRACT_RECONCILIATION.md)


## Phase 8C-C6F.1 Rejected onboarding correction

[Migration 059](supabase/migrations/202612180059_vendor_rejected_profile_correction.sql) allows members of their own rejected Vendor to PATCH the existing 057 profile allowlist and makes the Phase 4 `can_edit` flag match that policy. Approval fields, decision history, evidence signing, banking and the creator-only resubmission RPC keep their existing contracts. Stage 057 first, then 059 before enabling rejected core editing in Windows. [Seller onboarding contract](FACTORY1800_PHASE8C_C6F1_SELLER_ONBOARDING_CONTRACT.md) · [Admin implementation and validation](FACTORY1800_PHASE8C_C6F1_ADMIN_IMPLEMENTATION_REPORT.md)

## Phase 8C-3A Vendor account and settings

Use the [Seller account contract](FACTORY1800_PHASE8C3_SELLER_ACCOUNT_CONTRACT.md) and [permission matrix](FACTORY1800_PHASE8C3_ACCOUNT_PERMISSION_MATRIX.md) for explicit profile and address projections, the 059 rejected-account correction, masked banking, verification history/signing and own membership. Migration 060 extends the existing Admin Vendor profile with read-only bank status and membership for independent Admins. Seller grants and existing write endpoints retain their prior constraints.

Approved core profile change requests and staff management require reviewed backend workflows. Persisted notification preference flags are not wired to delivery and remain outside the settings UI until Phase 8C-5. See the [Admin implementation report](FACTORY1800_PHASE8C3_ADMIN_ACCOUNT_IMPLEMENTATION_REPORT.md) for proposals and shared-staging prerequisites.

## Phase 8C-4A cross-module record navigation

Use the [Seller integration contract](FACTORY1800_PHASE8C4_SELLER_INTEGRATION_CONTRACT.md) and [cross-portal route matrix](FACTORY1800_PHASE8C4_CROSS_PORTAL_ROUTE_MATRIX.md) for all nine support relations, exact returns and Studio request focus, and legacy quotation routing. Migration 061 adds the support picker and the minimal historical return read while preserving the 057 browser restrictions. The Admin exact return and assignment routes supersede the original Phase 7 Admin destinations. The [Admin implementation report](FACTORY1800_PHASE8C4_ADMIN_INTEGRATION_REPORT.md) records local validation and remaining Windows and shared staging work.

## Final Vendor integration

The [final Windows Vendor integration contract](FACTORY1800_FINAL_VENDOR_INTEGRATION_CONTRACT.md) is the authoritative shared interface through 064. Use its route and UUID map, operational RPC projections, migration prerequisites, delivery preferences, reviewed profile updates and private media rules. Earlier examples that use wildcard reads, direct approved-profile writes or Admin dataset Storage locators have been superseded. See the [Admin completion report](FACTORY1800_FINAL_ADMIN_COMPLETION_REPORT.md), [cross-portal acceptance matrix](FACTORY1800_FINAL_CROSS_PORTAL_ACCEPTANCE_MATRIX.md) and [deployment checklist](FACTORY1800_FINAL_DEPLOYMENT_CHECKLIST.md) for validation and release requirements.

# Factory1800 Phase 5 Supplier Invoice contract

Phase 5 records original supplier invoices against actual catalogue fulfilment items. The record reconciles the supplier’s claim to existing agreed supply amounts and posted earnings. The printable received-invoice summary references the claim and its original PDF. Supplier-issued PDFs, customer sales invoices, commercial quotations, Custom Studio documents and settlement statements have separate entry points and identities.

## Shared schema

Migration [202612180053_supplier_invoices.sql](supabase/migrations/202612180053_supplier_invoices.sql) assumes the canonical Seller baseline and the Admin migrations through 052.

| Relation | Contract |
| --- | --- |
| `supplier_invoices` | Invoice UUID, generated `SINV-…` reference, owning vendor, origin, creator, current state, revision, last submitted version number, approved version number, active supplier number and timestamps. |
| `supplier_invoice_versions` | Compound key `(invoice_id, number)`. Supplier number, dates, INR amounts, supplier business/tax identity, reported prices and totals, original document ID, author party, shared notes, internal Admin notes and submitted timestamp. An unsent version can be edited. Submission freezes its contents. |
| `supplier_invoice_lines` | Identity is `(invoice_id, version, item_id)`. References `vendor_order_items.id` and `vendor_orders.id`. Captures the order number, product and variant description, full quantity, agreed unit amount and reported unit amount. |
| `supplier_invoice_allocations` | One active invoice/version per `vendor_order_items.id`. The compound foreign key identifies an exact submitted line. |
| `supplier_invoice_documents` | Original UUID, owning invoice UUID, immutable private object path, filename, size, uploader and registration timestamp. A submitted version can link only an original associated with the same invoice. |
| `supplier_invoice_events` | Append-only review/submission history with version, action, resulting state, actor, reason and timestamp. |
| `vendor_verification_commands` | Reused operation receipt store keyed by authenticated actor and caller request UUID. Phase 5 has its own command input namespace. |
| `vendor_orders`, `vendor_order_items`, `orders`, `order_items` | Existing ownership, catalogue lineage, fulfilment and payment eligibility, authoritative agreed unit supply price and quantity. |
| `vendor_transactions`, `vendor_settlements` | Read-only reconciliation. Existing earning and settlement tables retain authority for ledger, payable and payout status. |
| `vendor_invoice_identity`, `business_invoice_issuances` | Existing business identity and storefront/Studio issuance. The reported supplier registration number on a Phase 5 invoice is a claim snapshot. |
| `vendor_notifications`, `notifications`, `audit_logs` | Existing authorized inboxes and legacy archive evidence. |
| Storage `supplier-invoice-originals` | Dedicated private bucket, PDF only, maximum 15 MiB. The existing private legacy archive uses `return-attachments`. |

## Authorization

Use the shared Auth session. A Seller supplies `side: "vendor"` and requires membership in the requested vendor and an approved account. Admin uses `side: "admin"`, requires the existing Admin role and AAL2, and cannot review their own supplier. Admin can read a supplier’s submitted history even if the supplier subsequently becomes ineligible to transact. Drafts are private to their origin party. A correction draft is private to the party who first saves it. All parties authorized for the invoice can view submitted versions. Vendor projections omit Admin notes, reviewer actor UUIDs and private approval explanations. They include the correction/rejection reason, allowed actions, fulfilment references and their own earnings/settlement association. New projections omit customer identity, retail price and margin.

The six new tables enable RLS and revoke direct browser grants. The public invoice RPCs authorize each call. Storage restricts direct access to eligible invoice prefixes for new uploads and registered originals visible through an authorized draft or submitted version. No service credentials are needed for the structured flow.

## Exact RPCs

All functions are in `public`. Invoke through Supabase PostgREST using the named arguments.

| RPC signature | Response |
| --- | --- |
| `supplier_invoice_candidates(side text, supplier uuid, target uuid default null, search text default '', page_number integer default 1)` | `{count,rows}`. Each row includes `item_id,order_id,order_number,product_name,variant_description,quantity,agreed_unit_paise,delivered_at`. Pass the invoice UUID as `target` to include its current allocations during correction. |
| `supplier_invoice_command(target uuid, supplier uuid, side text, action text, expected_revision integer, request_id uuid, body jsonb default '{}')` | `{id,reference,state,revision,version}`. For create send `target:null` and revision 0. For other actions use the persistent invoice ID and current revision. |
| `supplier_invoice_register_original(target uuid, side text, object_path text, filename text)` | `{id,filename,size_bytes}`. Validates a previously uploaded object by exact invoice and actor prefix, Storage ownership, file metadata and size. Identical path, filename and actor can retry safely. |
| `supplier_invoice_original(target uuid, side text, version_number integer)` | `{bucket,path,filename,mime_type,size_bytes}`. The locator verifies invoice scope, version visibility, associated original and actual private object. It does not accept a client path. Sign the returned location with the same Auth session as described below. |
| `supplier_invoice_detail(target uuid, side text)` | Invoice header plus `vendor_name,allowed_actions,versions,events`. |
| `supplier_invoice_list(side text, supplier uuid default null, status_filter text default null, search text default '', from_date date default null, to_date date default null, page_number integer default 1)` | `{count,rows,summary}`. Seller calls require its vendor UUID. Admin can pass null for all authorized vendors. |

List rows contain `id,reference,vendor_id,origin,state,updated_at,vendor_name,supplier_number,invoice_date,received_date,total_paise`. Search matches reference, supplier number, business, store and vendor order number. Date bounds are inclusive on invoice date. Select one of the persisted states or `awaiting` for submitted, resubmitted and under review. Use null for all visible statuses. `count` is the filtered total. `summary` uses vendor, search and date filters before the status selection. It includes `recorded_paise,approved_paise` as exact decimal strings and numeric `awaiting,corrections_requested,rejected`. The recorded aggregate uses each invoice’s latest submitted version, including rejected claims. The approved aggregate only uses approved records. Neither aggregate measures payments or outstanding balances.

Detail header includes `id,reference,vendor_id,origin,state,revision,version,approved_version,supplier_number,created_at,updated_at`. Version objects include `invoice_id,number,author_side,submitted_at,supplier_number,invoice_date,received_date,currency,supplier_business,supplier_tax_id,document_id,subtotal_paise,tax_paise,tax_mode,adjustment_paise,adjustment_reason,total_paise,shared_notes,document,lines`. Admin also receives `internal_note`. The `document` is null or `{id,filename,size_bytes,mime_type,available}`. Each line contains candidate identity/name/quantity fields except `delivered_at`, plus `reported_unit_paise,agreed_paise,reported_paise,currently_eligible,earning_id,settlement_id,settlement_status,eligible_earning_paise,matched_paise`. Event objects contain `id,invoice_id,version,action,state,actor_side,occurred_at` and permitted `reason`. Admin events also contain `actor_id`.

## Order eligibility and amount rules

- One invoice can cover up to 100 different exact order-item IDs belonging to one vendor. Select full quantities. Partial allocations, SKU matching and free-text purchase items are outside this contract.
- Each item must have a positive agreed snapshot price and quantity, an exact linked storefront order item, and a delivered vendor order in INR with a delivery timestamp. The linked storefront order must be delivered and paid in INR. The line must be delivered. Open or completed return evidence can make a parent order or vendor fulfilment ineligible according to the existing settlement return predicates. The settlement cycle and return-window age still govern when a payable is posted by the existing settlement process.
- A work order with a recorded legacy invoice is excluded. Phase 5 also prevents a legacy claim on work already allocated by the structured workflow. Active supplier invoice numbers are unique per vendor after case normalization. The old archive participates in collision checks. Drafts and rejected invoices leave the number available, subject to any other active or legacy claim.
- Drafts do not reserve items. The first accepted submission locks the relevant storefront orders, vendor orders and items and reserves each complete line. Corrections retain the last submitted allocations until successful resubmission or rejection. Resubmission switches allocations atomically. Rejection releases them. Approval retains them and revalidates the original, source identity, quantities, agreed price and eligibility. If a later return occurs, current matching can change while the approved version remains preserved.
- All new monetary inputs are integer **paise**. The supported currency is INR. Unit amounts and subtotals are nonnegative. Tax is the supplier-reported amount, with `none`, `inclusive` or `exclusive` treatment. Inclusive tax is part of the line subtotal and cannot exceed it. Exclusive tax adds to the subtotal. A signed adjustment needs an explanation when nonzero. Submitted subtotal must equal the sum of reported unit price × full line quantity. Total must equal subtotal + adjustment + exclusive tax and be positive. The API bounds entered monetary amounts at ₹90,000,000,000.00. It does not calculate statutory rates or supplier liability.
- The agreement comparison uses immutable supply snapshots, never a catalogue retail price or current assignment price. A discrepancy in line prices or total requires an Admin explanation before approval.
- Existing `vendor_transactions.amount` uses rupees. A posted `earning` row must match the exact vendor/order source `catalog:<vendor-order-uuid>`, INR, and the full delivered work-order total once converted by `amount * 100`. A matching line receives the corresponding agreed-share earnings and, when present, the existing settlement UUID/status. A supplier line reconciles to posted earnings only when its reported unit amount equals the recorded agreed unit amount. Draft and historical projections compute live eligibility/associations as of the read. Consumers should cap the sum of matched lines at the invoice amount and show the difference as **unmatched claim amount**. Settlement status is context, not an invoice-specific payment allocation.

## Commands and versions

| State | Action and party | Result |
| --- | --- | --- |
| None | `create` by authorized Seller or Admin | Private `draft`, revision and submitted version 0 |
| `draft`, `corrections_requested` | `save` by the party preparing the draft | Saves unsent header, original and selected lines. Increments revision. |
| `draft` | `submit` by its origin party | `submitted`, version 1. Admin-origin entries are received records. |
| `submitted`, `resubmitted` | Admin `start` | `under_review` |
| `under_review` | Admin `corrections` with reason | `corrections_requested` |
| `corrections_requested` | Seller or Admin `submit` | `resubmitted`, next immutable version |
| `under_review` | Admin `approve` | `approved`, pins the exact approved version |
| `under_review` | Admin `reject` with reason | `rejected`, retains version, original and event history |
| `approved` | Admin `flag` with reason | Keeps the approved version and allocation, appends a post-approval issue event and sends a Vendor notice |

Every command except create advances revision. Only submit advances the submitted version. Place the last submitted version into the correction form. A replacement PDF uses a new object and document ID. If correction is metadata-only, the previous PDF may be reused. The first saved correction draft determines the editing party. A rejected invoice can be recorded again as a new draft with a new ID while the rejected record stays visible.

For a post-approval correction, flag the issue in Admin and retain the approved file and line association. Reconcile with the supplier and finance owner using the actual corrected original, credit document or dispute evidence. Any approved reversal, reallocation, credit or payout impact requires a separately authorized financial process before changing settled obligations. The Phase 5 flag records the discrepancy for that handoff and does not create an accounting entry.

Example Seller submission after creating an invoice draft and registering an original.

```ts
const { data, error } = await supabase.rpc('supplier_invoice_command', {
  target: invoiceId,
  supplier: vendorId,
  side: 'vendor',
  action: 'submit',
  expected_revision: revision,
  request_id: operationId,
  body: {
    supplier_number: 'INV-804',
    invoice_date: '2026-12-17',
    currency: 'INR',
    supplier_business: 'Example Textiles',
    supplier_tax_id: null,
    document_id: originalId,
    subtotal_paise: 20010,
    tax_mode: 'exclusive',
    tax_paise: 11,
    adjustment_paise: -2,
    adjustment_reason: 'Supplier discount',
    total_paise: 20019,
    shared_notes: 'Two pieces from the listed fulfilment',
    lines: [{ item_id: fulfilmentItemId, quantity: 2, reported_unit_paise: 10005 }],
  },
})
// { id: invoiceId, reference: 'SINV-17', state: 'submitted', revision: 1, version: 1 }
```

Admin can pass `received_date` and `internal_note`. Seller must omit both. The server assigns the first receipt date in Asia/Kolkata when none is supplied and retains the prior received date for Seller corrections. Supplier dates cannot be in the future or after receipt. Admin decisions use `body: {reason: "..."}` when required. On network retry reuse the same exact payload and request ID. Reload detail before retrying an operation rejected with `40001`. Reusing an ID with a different payload returns `22023`. Denials can return `42501`, duplicate numbers `23505`, and ineligible lines or inconsistent submissions `23514`.

## Private original workflow

1. Create the invoice first. Make a unique path `<invoice-uuid>/<signed-in-auth-uuid>/<random-uuid>.pdf`.
2. Upload the supplier-issued PDF through `supabase.storage.from('supplier-invoice-originals').upload(path, file, { contentType: 'application/pdf', upsert: false })`. Enforce nonempty PDF and maximum 15 MiB. Phase 5 verifies declared MIME, ownership, object existence and size at registration. Admin still inspects the source PDF.
3. Call `supplier_invoice_register_original({target:invoiceId, side:'vendor', object_path:path, filename:file.name})`. If registration fails or the response is lost, retry with the same values after checking upload success. An uploaded but unregistered object cannot substantiate a submitted invoice. Once registered, pass its document ID to save or submit. An abandoned upload can remain unlinked. No browser requests can overwrite or delete archived objects.
4. Read the version’s `document.available`. When the user opens the original, call the version locator then `supabase.storage.from(location.bucket).createSignedUrl(location.path, 60, { download: location.filename })` for a download. Omit the download option for preview. Refresh the authorization and URL when expired. Keep links out of persisted state, inbox messages and logs.

**Legacy Seller download** continues to call `POST vendor-catalog-invoice` with `{vendor_order_id}` and the caller bearer token. It returns `{signed_url,expires_in}` using the service-only `vendor_catalog_invoice_path(target uuid, actor uuid) → text` resolver and private `return-attachments`. It resolves the legacy order’s current slot. Structured originals have a separate invoice UUID and version contract. Existing `admin_record_catalog_vendor_invoice(target uuid, invoice_number text, attachment text, correction_reason text default null) → void` remains for the legacy slot, subject to the overlap guard. Historical legacy order slots are left in that archive and no monetary values are inferred.

## Notifications and Windows implementation

| Event | Inbox and exact destination |
| --- | --- |
| Seller submits or resubmits | Admin `notifications.data.url = /admin/vendors/vendor-invoices/<invoice-uuid>` |
| Admin records or resubmits a received invoice, starts review, requests corrections, approves, rejects or flags an approved issue | Seller `vendor_notifications.destination = /invoices/<invoice-uuid>` |

The Seller entry route is `/invoices`. Authorize access when resolving every deep link. Successful duplicate command retries return the committed result and do not send another notification.

Regenerate Windows types from the shared isolated Supabase staging schema. Implement Seller list and detail, candidate selection using common item IDs and full quantities, versioned draft and correction forms, original upload/registration, explicit currency/paise handling, version-specific preview/download, approved-version display, and read-only earning/settlement matching. Preserve the existing legacy order-based download in the order UI. Use server-provided actions and reason/history fields. Keep internal review notes, customer data, margin and supplier-side tax issuance away from this UI.

Staging must use the canonical Seller baseline and reconcile the 048–052 history against actual schema before applying 053. The legacy Edge Function requires a separately authorized staging deployment. The structured flow uses only the authenticated Storage SDK and the new RPCs. Verify:

- Single- and multiple-fulfilment invoices through Seller and Admin, including receipt date and full line quantities.
- Cancellation, returns, currency, ownership, duplicate allocation, exact arithmetic and stale/concurrent decisions.
- New private PDF upload, wrong MIME and oversize denial, successful owner signing, other-tenant and AAL1 denial, expiry, replacement, and opening both submitted versions from real Storage.
- Actual legacy private archive download for the correct vendor through the Edge Function, and denial for a second vendor.
- Corrections/resubmission, approval, rejection, flagged post-approval issues, correct deep links and exactly one notification on retry.
- A settlement earning association visible from an approved invoice without a new ledger entry or a payment state change.

## VEN-039 and Phase 6 handoff

Supplier tax invoice issuance remains a separate business decision. Confirm the actual seller and supplier invoice issuer, documentary authority for any delegation, applicable registration and place-of-supply inputs, invoice series ownership, tax and credit-note responsibility, downstream reporting obligations, and review, retention and cancellation rules before designing issuance. The business and qualified tax owners must approve the operating model. The existing `vendor_invoice_identity` record is registration metadata and does not establish delegated issuance authority.

Phase 6 can use immutable invoice/version/item snapshots and the read-only existing earning/settlement association. It still needs approved payment allocation rules across invoices and settlements, partial-payment and credit handling, payout evidence, reconciliation and reversals, and a consistent outstanding balance definition. No payable, ledger entry or payout status is inferred from invoice approval.

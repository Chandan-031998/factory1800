# Factory1800 Custom Studio vendor contract

The callable functions below are in the `public` schema. This contract follows migrations 030–033 and 036, including configured pricing and pre-agreed suppliers from 045 and the Admin notification correction in 046.

Seller Central’s **Custom Requests**, **Quotations** and **Custom Production Orders** use the same `studio_vendor_portal(target uuid)` response. The server returns `42501` for a foreign vendor UUID or a vendor whose status is pending verification, suspended or rejected. The vendor assignment and production mutation RPCs independently enforce approved ownership at each write. The five local Studio suites passed 30 check groups, including portal and production mutation denials for all three unapproved states. [Phase 4 SQL coverage](supabase/tests/custom_studio_phase4.test.sql) · [Final handover](FACTORY1800_FINAL_BACKEND_HANDOVER.md)

## Identity, dates and amounts

- Use a signed-in Supabase session. Studio vendor membership means a row in `vendor_users` for `auth.uid()` and the relevant vendor, with `vendors.status = 'approved'`. The membership function accepts both owner and member roles. Admin-only Studio actions require `customisation_admin()`, which checks the existing administrator role and Auth assurance level `aal2`. Supplier selection also checks manufacturing eligibility, including approved and available capability, the Studio category, and the requested quantity against the supplier’s minimum and monthly capacity.
- An assignment action uses the customization **request UUID** as `target` and the specific assignment UUID as `payload.assignment_id`. A portal read uses the **vendor UUID**. A production action uses the **production order UUID** as `target`. Use IDs returned by the API rather than the display references such as `F18-CUS-…` or `F18-CO-…`.
- All monetary amounts in this contract are integer **INR paise**. ₹1 = 100 paise. For example, ₹2,100.50 is `210050`. Convert decimal rupee input to whole paise before calling an RPC. The vendor quote stores the total of its three supply-cost components. A customer confirmation has its own selling price, discount, tax and advance. `tax_bps` and `advance_bps` are basis points, so 1,800 is 18% and 5,000 is 50%. The customer price function rounds tax on the discounted subtotal to paise, then rounds the advance calculated on the tax-inclusive total to paise.
- SQL `date` values in JSON are `YYYY-MM-DD` strings. Deadline and same-day checks in the assignment and production RPCs use the calendar date in `Asia/Kolkata`. Day bounds below are inclusive unless expressly stated.

The examples use an authenticated Supabase client with the permissions indicated. Variables such as `requestId`, `assignmentId`, `productionId` and `settlementId` refer to existing eligible records. Examples for different decisions start from the required state for that decision.

```ts
async function call(name: string, args?: Record<string, unknown>) {
  const { data, error } = await supabase.rpc(name, args)
  if (error) throw error
  return data
}

function indiaDay(offset = 0) {
  return new Intl.DateTimeFormat('sv-SE', { timeZone: 'Asia/Kolkata' })
    .format(new Date(Date.now() + offset * 86_400_000))
}
```

## Invitation, supplier quotation and revision

`studio_assignment_action(target uuid, operation text, payload jsonb default '{}') → jsonb` returns `{ "id": "<uuid>" }` for the single-assignment and quote examples below. For accept or decline the returned ID identifies the assignment. For `quote` it identifies the newly created quote version.

Every vendor response requires an owned assignment on a submitted request. Responses close when the request is `cancelled`, `rejected`, `closed`, `completed` or `in_production`, or when the assignment’s `quote_deadline` is before today. Payloads must be JSON objects of at most 65,536 bytes.

| User action | Exact operation | Payload, including UUID fields represented as JSON strings | Transition |
| --- | --- | --- | --- |
| Accept invitation | `accept` | `assignment_id` | `invited → accepted`. A repeated accept after acceptance fails the response predicate |
| Decline invitation | `decline` | `assignment_id`, optional `note` as text up to 2,000 characters after trimming | `invited`, `accepted` or `quoted → declined`. The note becomes `vendor_response` |
| Ask a question | `question` | `assignment_id`, required nonblank `note` as text up to 2,000 characters | Saves `information_request` while keeping the current status |
| Submit first supplier quotation | `quote` | `assignment_id` and the complete quote payload below | `accepted → quoted` |
| Revise supplier quotation | `quote` | Same complete quote payload. The server assigns the new version | `quoted → quoted`. Prior versions remain available |

### Quote payload

| Field | JSON form and validation |
| --- | --- |
| `assignment_id` | UUID string for the owned invitation |
| `manufacturing_paise`, `material_paise`, `customisation_paise` | Required whole paise, parsed as `bigint`. Each is 0–10,000,000,000. The sum must be 1–10,000,000,000. Send zero for a component with no charge |
| `production_days` | Integer 1–730 |
| `minimum_quantity` | Integer 1 through the request’s quantity |
| `valid_until` | Date from today in India through today + 365 days |
| `note` | Required nonblank terms, 1–4,000 characters after trimming. Stored as the quote’s `terms` |

The server calculates `total_paise` and `estimated_completion_on` using today in India plus `production_days`. Submit the three cost components even when revising just one. There is no vendor operation named `revise_quote`, and the vendor payload has no `quote_id`, `version`, `total_paise` or `terms` input.

```ts
await call('studio_assignment_action', {
  target: requestId,
  operation: 'accept',
  payload: { assignment_id: assignmentId },
})

// Alternative response on an eligible invitation.
await call('studio_assignment_action', {
  target: anotherRequestId,
  operation: 'decline',
  payload: { assignment_id: anotherAssignmentId, note: 'Unable to meet the delivery window.' },
})

const supplierQuote = {
  assignment_id: assignmentId,
  manufacturing_paise: 150000,
  material_paise: 45000,
  customisation_paise: 15000,
  production_days: 7,
  minimum_quantity: 1,
  valid_until: indiaDay(14),
  note: 'Includes the requested embroidery and finishing.',
}
await call('studio_assignment_action', {
  target: requestId, operation: 'quote', payload: supplierQuote,
})

// Second version while the assignment is still open and quoted.
await call('studio_assignment_action', {
  target: requestId, operation: 'quote',
  payload: { ...supplierQuote, material_paise: 50000, note: 'Updated material cost.' },
})
```

The accept and quote examples operate on the same assignment. The decline example uses another assignment so it does not close the one being quoted.

### Admin invitation and selection

| Operation on `studio_assignment_action` | Payload | Effect |
| --- | --- | --- |
| `assign` | `vendor_id` UUID string, `deadline` date today through today + 180 days, `note` 1–5,000 trimmed characters as instructions, optional `share_measurements` boolean (defaults to false), optional `references` array of up to 10 distinct attachment UUID strings from the request, without cleanup pending | Creates an `invited` assignment and sets the request’s production mode to `vendor`. Requires an eligible vendor and no selected supplier |
| `assign_many` | `vendor_ids` array of 1–25 distinct vendor UUID strings plus the same deadline, instructions and sharing fields as `assign` | Runs the same invitation operation for each vendor and returns `{}` |
| `select_vendor` | `assignment_id` | Requires `quoted`, an unexpired latest supplier quote, sufficient quantity, an eligible vendor and no existing selected assignment. Makes that assignment `selected` and other open invitations/accepted/quoted assignments `not_selected` |
| `withdraw` | `assignment_id`, `note` 1–2,000 trimmed characters | `invited`, `accepted`, `quoted` or `selected → withdrawn` |
| `clarify` | `assignment_id`, `note` 1–5,000 trimmed characters | Updates instructions and clears the outstanding question on an open or selected assignment |
| `choose_internal` | `{}` | Withdraws assignments in `invited`, `accepted`, `quoted` and `selected`, and sets production mode to `internal` |
| `fulfilment` | `assignment_id`, `vendor_fulfilment` boolean (defaults to false) | Requires `selected`. Setting true requires an approved capability profile with `supports_fulfilment` |

```ts
// Admin session, before the supplier responds.
await call('studio_assignment_action', {
  target: requestId, operation: 'assign',
  payload: {
    vendor_id: vendorId, deadline: indiaDay(7), note: 'Match the approved weave and finish.',
    share_measurements: true, references: [customerAttachmentId],
  },
})
// Admin session, after a current negotiable quotation has been submitted.
await call('studio_assignment_action', {
  target: requestId, operation: 'select_vendor', payload: { assignment_id: assignmentId },
})
```

## Quotation version history

`studio_vendor_accounts() → jsonb` returns approved vendor memberships as `[{id, name, role}]`. `studio_vendor_portal(target uuid) → jsonb` returns `{ capabilities, categories, assignments }` for the supplied vendor ID, after checking membership. Assignments include `request_id`, `latest_quote_id`, `status`, `quotes`, and permitted `files` and `production` data.

```ts
const portal = await call('studio_vendor_portal', { target: vendorId })
const assignment = portal.assignments.find(row => row.id === assignmentId)
const history = assignment?.quotes ?? []
const latest = history.find(row => row.id === assignment?.latest_quote_id)
```

`quotes` is newest version first for that assignment. Each record contains `id`, `assignment_id`, `version`, `total_paise`, `production_days`, `minimum_quantity`, `valid_until`, `estimated_completion_on`, `terms`, `created_by`, `created_at`, and `items`. The `items` object uses `manufacturing`, `material` and `customisation` as keys, with integer paise values. Version numbers are assigned per invitation. Each successful quote call appends a version, including a repeated submission while the invitation remains open. After an uncertain response, refresh the portal before retrying.

Admins can read the same supplier versions via `studio_manufacturing_admin(target uuid default null)` with the request UUID. Supplier members have no direct access through the manufacturing tables’ Admin-only select policies. Customer selling-price revisions are separate. In the request-owner/Admin workflow, `customisation_workflow_action(target uuid, operation text, payload jsonb default '{}')` uses `revise_quote` with a sent customer quotation `id` and a nonblank `note` to record the owning customer’s revision request. The quote becomes `revision_requested` and the request becomes `quotation_rejected`. Admin can prepare a new draft with `save_quote` and `source_id` referring to a previously sent customer quote on that request. This operation can clone the prior items and creates a new customer version.

### Screens that consume the portal

`studio_vendor_portal(target uuid) → jsonb` takes the owning **vendor UUID**. The function is granted to authenticated callers and the vendor membership predicate independently requires `vendor_users.user_id = auth.uid()`, that exact vendor ID, and `vendors.status = 'approved'`. Pending, rejected, suspended and other non-approved states return `42501`. The separate `studio_vendor_accounts()` response can be used to choose an approved vendor account.

| Seller Central screen | Projection |
| --- | --- |
| Custom Requests and invitation details | Use `assignments` from the portal. The assignment includes `id, request_id, vendor_id, status, quote_deadline, instructions, share_measurements, information_request, vendor_response, vendor_fulfilment, latest_quote_id, created_at, updated_at`. It adds vendor name, capacity, fulfilment support, previous completion metrics and a compact `request` with reference, product name, category, subcategory, quantity, required delivery and closed flag. `measurements` and `files` are conditional on sharing and workflow state. |
| Quotations, quote editor and quote history | Use each assignment’s `quotes` and resolve `latest_quote_id` against quote IDs. Earlier versions use that same array. Pre-agreed prices have the usual supplier record with agreed amount in `items.manufacturing`, zero material and customization, recorded agreement in `terms`, and selected assignment. There is no separate pre-agreed-price field or vendor-facing customer `pricing_basis` in this projection. |
| Custom Production Orders, progress, QC, shipping and related settlements | Use `assignments[].production`, null until released or when cancelled. Vendor header exposes `id, stage, stages, status, released_at, fulfilment_mode, planned_delivery_date, inspection_required`. Nested `updates` and `inspections` carry their authorized files, `shipment` drops dispatch address outside vendor fulfilment, and `settlement` includes recorded vendor payments. Use the separate financial-document contract for the settlement PDF. |
| Capability profile | Use portal `capabilities` and active `categories`; use the existing capability RPC to write. |

Vendor screens use these projections and the authorized RPCs below. Manufacturing-table SELECT policies admit AAL2 Admin and exclude a vendor-only session. Request-owner tables are a separate customer path, with no vendor read grant based on an invitation. The authorized Storage exceptions are scoped to returned bucket/path metadata. Refresh the portal after mutations to reconcile current stage, version, and authorization. [032](supabase/migrations/202612120032_custom_studio_vendor_production.sql#L790) · [045](supabase/migrations/202612160045_studio_configured_price.sql)

## Configured customer price and pre-agreed supplier price

These are Admin operations added in 045. The vendor’s part still uses the invitation response `accept`.

| RPC | Arguments | Behavior |
| --- | --- | --- |
| `admin_studio_configured_price` | `target uuid` (request ID) | Returns `{unit_price_paise, tax_bps, production_days}` or SQL null when ineligible. Requires an `under_review` request for one `existing` product, a published product with active customization settings, a configured `fixed_customer_price_paise` and `production_days`, and no `draft`, `sent` or `accepted` customer quote |
| `admin_send_studio_configured_price` | `target uuid`, `expected_unit_price_paise bigint` | Returns the customer quote UUID. The Admin must be different from the customer. The amount must match the preview. Creates a one-unit customer price record with `pricing_basis = 'configured'` and sends it through the existing quote workflow. The request moves through `quotation_prepared` to `quotation_sent`. The same configured amount returns the existing record if it is already `sent` or `accepted` |
| `admin_select_studio_agreed_supplier` | `target uuid` (request ID), `assignment uuid`, `agreed_supply_paise bigint` (1–10,000,000,000), `production_days integer` (1–730), `agreement text` (5–4,000 trimmed characters) | Returns void. Requires an AAL2 Admin who is neither the owning customer nor a member or creator of the supplier account, a one-unit request with a `sent` or `accepted` configured customer price, and an eligible vendor assignment in `accepted` before its deadline. Records a supplier version with the agreed amount in the manufacturing component and zero in the other two, using the invitation deadline as `valid_until`. Runs ordinary selection, moving the assignment through `quoted` to `selected`. An already selected assignment with the same latest amount and trimmed agreement is a no-op |

The customer price setting is pre-tax and independent of the agreed supplier amount. After the customer receives a configured price, the owner accepts it using the usual customer workflow. An ordinary supplier quotation remains available for a vendor that is still negotiating supply pricing.

```ts
// Admin session, before sending the configured price.
const preview = await call('admin_studio_configured_price', { target: requestId })
if (!preview) throw new Error('Request is ineligible for configured pricing.')
const customerQuoteId = await call('admin_send_studio_configured_price', {
  target: requestId, expected_unit_price_paise: preview.unit_price_paise,
})

// Admin session, after the selected supplier has accepted its invitation.
await call('admin_select_studio_agreed_supplier', {
  target: requestId, assignment: assignmentId,
  agreed_supply_paise: 210000, production_days: 7,
  agreement: 'Supplier confirmed ₹2,100 for one piece and seven production days.',
})

// Owning customer session, while the customer price confirmation is still valid.
await call('customisation_workflow_action', {
  target: requestId, operation: 'accept_quote', payload: { id: customerQuoteId },
})
```

`studio_quote_json` exposes `pricing_basis` as `quoted` or `configured` on customer quote records. The supplier’s pre-agreed version uses the regular supplier quote shape. The production order still requires customer design approval and verified payment covering the required advance. Migration 033 checks the payment ledger and protects payment/design transitions. Migration 036 replaces the payment-confirmation trigger function, checks that verified paise equals collected less refunded, and records billing and issuer snapshots. Its `studio_financial_document(kind text, target uuid)` supports a vendor settlement statement with `kind = 'settlement'` and the settlement UUID, available to Admin or that approved vendor’s members.

## Custom production actions

`studio_production_action(target uuid, operation text, payload jsonb default '{}') → jsonb` returns `{id, stage}`. `target` is the production order UUID. The response ID identifies the affected or newly written record when the operation supplies one. Otherwise it is null. Clients should refresh the portal after a transition, especially after Admin `complete`, which delegates completion and may return the stage read before that change.

A vendor can act on a released, non-cancelled order linked to its selected assignment and must remain an approved member. Ordinary production writes require `status = 'in_production'` and `released_at`. Admin starts production via `customisation_workflow_action` with the **request** UUID, `operation = 'start_production'` and `payload = {}`, after an accepted customer price, verified payment and the latest approved design. The release trigger binds the selected vendor and snapshots agreed supply cost. Default stage order is:

```text
order_confirmed → material_procurement → design_preparation → manufacturing
→ stitching → embroidery → finishing → quality_inspection → packaging
→ ready_for_dispatch → shipped → delivered → completed
```

Use the returned production `stages` array. An Admin category template may remove optional steps while preserving their order. `order_confirmed`, `manufacturing`, `ready_for_dispatch`, `shipped`, `delivered` and `completed` are mandatory, and a template requiring inspection includes `quality_inspection`.

| Exact operation | Who | Payload and transition |
| --- | --- | --- |
| `advance` | Vendor or Admin | `stage` text naming the next configured stage, optional `note` text. Excludes `shipped`, `delivered`, and `completed`. Leaving `quality_inspection`, or advancing to `ready_for_dispatch` with inspection required, needs the latest inspection to be `passed` |
| `progress` | Vendor or Admin | Nonblank `note` text, at most 4,000 trimmed characters. Writes a `recorded` update with the current stage |
| `shortage`, `issue` | Vendor or Admin | Nonblank `note` text, at most 4,000 trimmed characters. Writes a `pending` update with the current stage |
| `extension` | Vendor or Admin | `note` as above, `requested_date` date later than today in India and the planned delivery date, if set. Writes a `pending` update |
| `extra_charge` | Vendor or Admin | `note` as above, `amount_paise bigint` from 1 to 10,000,000,000. Requires a vendor assignment. Writes a `pending` update. Approval adds the amount to the settlement |
| `approve_change`, `reject_change` | Admin | `id` UUID of a pending update on this order, `note` 1–2,000 trimmed characters. Changes review status to `approved` or `rejected`. Approval updates the planned delivery date for an extension, or adds the approved charge to the vendor settlement |
| `inspect` | Vendor or Admin | `checks` object with exactly `condition`, `material`, `colour`, `design`, `measurements`, `finishing`, `quantity`. Each value is `pass`, `fail` or `not_applicable`. Optional `defects` and `note` text, each capped at 3,000 characters. At `quality_inspection`, creates a `pending` inspection. Only one can be pending per order |
| `inspection_review` | Admin | `id` UUID of the pending inspection, `outcome` in `passed`, `failed`, `rework_required`, `note` 1–2,000 trimmed characters. The order must be at `quality_inspection`. Reserved photos must exist in Storage with matching MIME and size. Passing requires `condition` and `quantity` both `pass` and zero `fail` values. Failure or rework sends the order to `finishing` if configured, otherwise `manufacturing` |
| `dispatch_address` | Admin | `recipient`, `phone`, `address`, `city`, `state`, `pin` as text. On a `confirmed` or `in_production` vendor-fulfilled order before shipment. Recipient 1–120, address 1–300, city/state 1–100 characters, phone 8–24 permitted phone characters, PIN six digits starting 1–9 |
| `dispatch` | Admin or an authorized vendor fulfiller | `courier` nonblank text ≤120 characters, `tracking_number` nonblank text ≤160, `dispatch_date` date no later than today, `estimated_delivery` date on or after dispatch, optional `tracking_url` as HTTPS ≤1,000 characters and optional `note`. Requires `ready_for_dispatch → shipped`, a passed inspection if required, and a verified dispatch address for vendor fulfilment. The vendor can dispatch only with `fulfilment_mode = 'vendor'`. Factory1800 fulfilment uses Admin |
| `deliver` | Admin or an authorized vendor fulfiller | `delivered_on` date between recorded dispatch and today, optional `note`. Requires `shipped → delivered`. The same fulfilment-mode rule applies as for dispatch |
| `complete` | Admin | `{}`. Requires delivery at `delivered` with a recorded delivery date. Delegates completion to the customer workflow, setting production and request status to `completed` and the production stage to `completed` |
| `settlement_payment` | Admin | `amount_paise bigint` from 1 through outstanding balance, `kind` of `advance` or `balance`, and `note` as the actual payment reference, 1–160 trimmed characters. Available in `in_production` or `completed`, with `balance` available only in `completed`. Records an externally confirmed payment |

The shared update branch also parses optional `requested_date` and `amount_paise` for its five update operations. The mandatory combinations are in the table. When sending amount on an update, the table constraint still requires positive paise within 10,000,000,000.

```ts
const production = (operation: string, payload: Record<string, unknown>) =>
  call('studio_production_action', { target: productionId, operation, payload })

// Examples run at their respective stages.
await production('progress', { note: 'Main body finished. Border work in progress.' })
await production('shortage', { note: 'Matching thread is temporarily out of stock.' })
await production('issue', { note: 'Please confirm the edge finish on the approved sample.' })
await production('extension', { note: 'Replacement thread is in transit.', requested_date: proposedDate })
await production('extra_charge', { note: 'Additional finishing requested.', amount_paise: 7500 })
await production('advance', { stage: 'manufacturing' }) // If manufacturing is next in this order’s plan.

const inspection = await production('inspect', {
  checks: {
    condition: 'pass', material: 'pass', colour: 'pass', design: 'pass',
    measurements: 'pass', finishing: 'pass', quantity: 'pass',
  },
  note: 'One piece inspected against the approved design.',
})

// Admin session, after any reserved photographs have finished uploading.
await production('inspection_review', { id: inspection.id, outcome: 'passed', note: 'Approved for packing.' })
await production('approve_change', { id: pendingUpdateId, note: 'Reviewed and approved.' })

// At ready_for_dispatch, for an authorized vendor-fulfilled order with a verified address.
await production('dispatch', {
  courier: 'Example Courier', tracking_number: 'FS12345678',
  dispatch_date: indiaDay(), estimated_delivery: indiaDay(3),
  tracking_url: 'https://example.com/track/FS12345678',
})
// On or after the recorded dispatch date, once the parcel is delivered.
await production('deliver', { delivered_on: indiaDay() })
```

```ts
// Admin session, before dispatch on a vendor-fulfilled order.
await production('dispatch_address', {
  recipient: 'Example Recipient', phone: '+91 9999900000',
  address: '10 Example Street', city: 'Bengaluru', state: 'Karnataka', pin: '560001',
})
// Alternative to approving this still-pending update.
await production('reject_change', { id: anotherPendingUpdateId, note: 'Use the approved materials.' })
// After delivery:
await production('complete', {})
// After independently confirming the completed order's outstanding balance payment:
await production('settlement_payment', {
  amount_paise: 210000, kind: 'balance', note: 'BANK-TRANSFER-EXAMPLE-001',
})
const statement = await call('studio_financial_document', { kind: 'settlement', target: settlementId })
```

## Authorized attachments

| Bucket | Vendor access |
| --- | --- |
| `customisation-references` | Read only through a specific attachment UUID shared on an owned assignment in `invited`, `accepted`, `quoted` or `selected`. The request cannot be `cancelled`, `closed` or `rejected`, and the attachment cannot be pending cleanup |
| `customisation-workflow` | Read only for image attachments on the design linked to the released, non-cancelled production order with the vendor’s selected assignment. General customer/Staff message files and unshared draft design files remain governed by their own workflow policies |
| `customisation-manufacturing` | Private portfolio, production update and inspection images. Vendor access is scoped to its own approved account or the selected assignment on a released, non-cancelled production order. Upload and deletion require the uploader identity. Production writes also require the order to be `in_production`. Inspection writes additionally require `pending` |
| `customisation-settlement-proofs` | Admin only. `studio_settlement_extras(target uuid)` lets the approved vendor read adjustments for its own settlement. The `proofs` projection is null for vendors. The Admin RPC `studio_settlement_proof(payment uuid)` accepts a vendor settlement payment UUID and reserves its proof path |

The Storage policies call `studio_vendor_can_read_reference(bucket text, path text) → boolean` for reference/design images, and `studio_manufacturing_file_access(path text, writing boolean) → boolean` for manufacturing images. Retrieve the file with the same authenticated Storage client and the returned object path. Customers reserve their own draft references with `customisation_reserve_attachment(target uuid, attachment uuid, field text, filename text, mime text, bytes integer)`. Studio settings apply the count, file-type and size limits. Vendors read only the files explicitly authorized through their assignment. Admin specification sharing in 033 uses `studio_send_specification(target uuid, design uuid)` for an eligible draft design and accepted customer price. The customer receives the design for approval. Vendor design access begins at production release and stays scoped to the linked design.

Supplier invoices archived against catalogue fulfilments use the separate `vendor-catalog-invoice` Edge Function. Studio settlement statements continue to use `studio-documents` with `kind: 'settlement'` and the Studio settlement UUID. [Catalogue invoice contract](VENDOR_INTEGRATION.md#signed-supplier-invoice-download)

```ts
// Read exactly the bucket and object_path returned in an assignment’s files.
const file = assignment.files[0]
const { data, error } = await supabase.storage
  .from(file.bucket)
  .createSignedUrl(file.object_path, 60, { download: file.filename })
if (error) throw error
const downloadUrl = data.signedUrl
```

### Reserve, upload and remove manufacturing evidence

`studio_manufacturing_file_reserve(parent text, target uuid, payload jsonb) → jsonb` returns the reservation row including `id` and `object_path`. The payload fields are `filename text`, `mime text`, and `bytes integer`. The filename must be 1–255 characters with a matching JPEG, PNG or WebP extension and without path separators or control characters. MIME is `image/jpeg`, `image/png` or `image/webp`. Size is 1–10,485,760 bytes.

| `parent` | `target` | Reservation scope |
| --- | --- | --- |
| `portfolio` | Vendor UUID | Approved member with a saved capability profile, up to 20 images |
| `progress` | Production update UUID | Caller created a `progress`, `shortage`, `issue`, `extension` or `extra_charge` update, up to 10 images per update |
| `inspection` | Pending inspection UUID | Inspection author or Admin, up to 10 images per inspection |

```ts
const reservation = await call('studio_manufacturing_file_reserve', {
  parent: 'inspection',
  target: inspection.id,
  payload: { filename: 'inspection.jpg', mime: 'image/jpeg', bytes: jpegFile.size },
})
const bucket = supabase.storage.from('customisation-manufacturing')
const { error: uploadError } = await bucket.upload(reservation.object_path, jpegFile, {
  contentType: 'image/jpeg', upsert: false,
})
if (uploadError) throw uploadError

// If removing the image while the write policy still permits it:
const { error: removeError } = await bucket.remove([reservation.object_path])
if (removeError) throw removeError
await call('studio_manufacturing_file_remove', { target: reservation.id })
```

`studio_manufacturing_file_remove(target uuid) → void` accepts the **file reservation UUID**, checks the write policy and requires the Storage object to be absent. Inspections lose file write permission after review. Production evidence returned by the portal carries its object path and upload state. Use `customisation-manufacturing` for those files.

## Source map

- [030 — request ownership, attachment reservations and Studio Admin role](supabase/migrations/202612120030_custom_studio.sql)
- [031 — customer quotation, design and order lifecycle](supabase/migrations/202612120031_custom_studio_management.sql)
- [032 — supplier assignments and quotes, manufacturing actions and Storage permissions](supabase/migrations/202612120032_custom_studio_vendor_production.sql)
- [033 — payment ledger, attachment limits, specifications and settlement proof access](supabase/migrations/202612120033_custom_studio_commerce.sql)
- [036 — updated payment confirmation and financial documents](supabase/migrations/202612130036_business_invoices.sql)
- [045 — configured customer price, pre-agreed supplier price and quotation projection](supabase/migrations/202612160045_studio_configured_price.sql)
- [Admin client implementation for vendor portal, production and Storage calls](src/features/studio-manufacturing/api.ts)

Migration 046 keeps Studio notification triggers and templates in place and resolves the request and service-request recipient branches against the current `admin` role. The local regressions verify submission, quote acceptance, design approval and support notifications. [046](supabase/migrations/202612170046_studio_notification_roles.sql)

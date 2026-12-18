# Factory1800 final Windows Vendor integration contract

This is the receiver contract for the linked Windows Vendor application. It covers the shared backend through migration 064 and supersedes earlier examples that use wildcard projections, browser evidence locators, legacy commercial quotation routes or direct approved-profile updates. Use Auth with a publishable project key. Onboarding and support use eligible membership scope. Operational reads and writes require the selected Vendor to be approved and owned by the caller. Admin decisions use independent AAL2 authorization. Supplier amounts and retail prices are separate. Customer orders can have several lines and quantities. Supply prices come from saved agreement snapshots.

## Routes and UUIDs

| Windows route | Canonical target | Source and destination rules |
| --- | --- | --- |
| `/onboarding`, `/settings` | Vendor UUID | Use own membership and onboarding status. Profile decisions use `/settings?section=profile&change=<request UUID>`. |
| `/documents?document=<id>` | `vendor_documents.id` | Resolve the current or permitted historical evidence by ID. Request a new signed URL when expired. |
| `/products/:id`, `/inventory` | `vendor_products.id` | An approved curated product still has a separate ID. Dataset history remains on the submission. |
| `/assigned-products/:id` | `catalog_vendor_assignments.id` | Ended assignments keep their original UUID. Product UUIDs belong in the assignment’s product context. |
| `/orders/:id`, `/shipping` | `vendor_orders.id` | Shipment focus `#shipment-<vendor_shipments.id>` must match that fulfilment’s scoped pickups or 057-safe shipment rows. Customer order UUIDs are Admin-only destinations. |
| `/returns?case=<id>` | `vendor_return_cases.id` | Resolve the case through `vendor_return_record` independent of list pagination. |
| `/commercial-quotations/:id` | `commercial_quotes.id` | An immutable version uses `commercial_quote_versions.id` inside the authorized quote. Studio and legacy quote UUIDs use different contexts. |
| `/custom-requests?request=<id>`, `/quotes`, `/custom-orders` | `customisation_requests.id` for focus | Resolve `assignments[].request_id` from `studio_vendor_portal`; retain the selected Vendor context. Actions still take an assignment, quote or production UUID as documented below. |
| `/category-requests/:id` | `vendor_category_requests.id` | Use request detail and authorized versions. |
| `/invoices/:id`, `/settlements/:id` | `supplier_invoices.id`, `vendor_settlements.id` | Legacy invoice download uses a Vendor fulfilment UUID. Legacy quotation headers are Admin archive only. |
| `/support/:id`, `/support/new` | `vendor_support_tickets.id` | Create through the support command. Use exact related IDs in this table. Preserve conversation for eligible non-approved accounts. |
| `/notifications`, Studio inbox | `vendor_notifications.id`, `notifications.id` respectively | Separate organization and personal inboxes. Use only relative destinations on the supported route map. Reauthorize on navigation. |
| `/reports`, `/reviews` | Vendor UUID | Use reports and aggregate published ratings below. Marketing remains Factory1800-controlled. |

If a valid route points to a missing, inaccessible or removed record, show a uniform unavailable state with a way back to its workspace. Unknown destinations fall back to the inbox. The Admin destinations and additional historical identity mappings are in the [cross-portal route matrix](FACTORY1800_PHASE8C4_CROSS_PORTAL_ROUTE_MATRIX.md).

## Identity, onboarding, account and documents

- Resolve `vendor_users` for the actual Auth user. Select only `vendor_id,role` and explicit nested `vendors(id,status,store_name,business_name,logo_url)`. First-owner bootstrap is a self-owned draft insert protected by 057. Staff roster/role and ownership mutation have no browser write contract.
- Vendor profile projection is `id,business_name,store_name,business_description,business_type,year_established,website_url,business_email,business_phone,logo_url,banner_url,status,onboarding_step,onboarding_completed,approved_at,updated_at`. 057 direct UPDATE fields are `business_name,store_name,business_description,business_type,year_established,website_url,business_email,business_phone,logo_url,banner_url,onboarding_step` during allowed onboarding states. For rejected accounts 059 requires a current owning Vendor member and the row stays rejected. Update using Vendor ID, last `updated_at` and current state. Refetch if no row or denied.
- `vendor_addresses` allows owning-member reads and eligible state writes for `id,vendor_id,address_type,address_line1,address_line2,city,state,country,postal_code,landmark,contact_name,contact_number,created_at`. Use `registered,pickup,return` and scope by the exact Vendor and address IDs. Under-review and suspended account address writes are blocked. Use authoritative reviewed category and agreement records. Keep legal identity, documents and banking outside the profile change payload.
- `vendor_onboarding_status(target uuid) → jsonb` returns `{id,status,store_name,business_name,onboarding_step,completed,updated_at,submitted_at,reviewed_at,remarks,submission_blockers,review_blockers,can_edit,can_upload,can_submit,bank_on_file,history}`. History rows are `{id,created_at,action,from_status,status,note}`. Use authoritative capability flags.
- `vendor_submit_onboarding(target uuid,expected_updated_at timestamptz,request_id uuid) → jsonb` returns `{id,status,updated_at}`. Only the creator may submit an eligible draft or rejected account. Send a stable request UUID. `40001` is stale, `23514` indicates incomplete readiness and `42501` indicates unavailable scope.
- `vendor_bank_accounts_status(target uuid)` and `vendor_save_bank_account(target uuid,account_id uuid,expected_revision uuid,holder_name text,new_bank_name text,account_number text,ifsc_code text default null,branch text default null)` return table rows `{id,bank_name,masked_account_number,status,account_on_file,created_at,revision}`. The save requires both creator and current owner. Use null account ID/revision for initial entry, otherwise send exact account and revision. Holder and bank name are 1–120 characters, account number 6–18 digits, optional IFSC uses four uppercase letters, zero and six uppercase alphanumerics; branch max 120. The browser sends the full number only in the save request. `40001` means stale or concurrent creation. `55000` means Vault is unavailable. Initial or replaced data is pending verification. The browser must not query ciphertext or the bank table.
- `vendor_documents_status(target uuid)` lists registered evidence metadata. The upload/registration and signer interfaces below preserve private paths and 057 restrictions. `vendor_verification_storage(target uuid)` resolves the configured private bucket and permitted upload prefix. The browser gets permission to upload only where verified by that response and Storage RLS. For signed reads use the server-issued URL through the approved signer.

### Approved profile changes (063)

| Callable RPC | Arguments | Result and authority |
| --- | --- | --- |
| `vendor_profile_change_inbox` | `target uuid, side text, page_number integer default 1, change_id uuid default null`. Windows passes `side='vendor'`. | `{profile,can_submit,count,rows:[{id,state,proposed,baseline,review_note,created_at,reviewed_at}]}`. Member scope. An exact missing request returns an empty result. Admin uses independent MFA with `side='admin'`. |
| `vendor_submit_profile_change` | `target uuid, request_id uuid, changes jsonb` | `{id,state}`. Approved owner only. Submit only changed fields from `store_name,business_description,website_url,business_email,business_phone`. Exact retry keeps the same UUID and creates one request. One pending change per Vendor. |
| `admin_review_vendor_profile_change` | `target uuid, change_id uuid, approve boolean, note text` | `{id,state}`. Admin only. The review reason is 3–1000 trimmed characters. Approval compares the proposed fields against their recorded baseline before updating. Review and notification are transactional. |

Store name is 2–120 characters, description up to 2000, HTTPS website up to 500, validated email up to 254 and phone 7–18 digits including a permitted formatting length of 32 characters. Optional values use null to clear. Existing business email and phone cannot be cleared. Legal business name, type, ownership and media identity changes require their own approval authority. No direct approved-profile PATCH is granted.

## Product datasets and inventory

Select and write own editable `vendor_products` fields from the Seller baseline, including `id,vendor_id,category_id,name,slug,sku,brand,short_description,description,vendor_price,suggested_price,available_quantity,low_stock_threshold,approval_status,approval_notes,submitted_at,updated_at`. Keep parent and active variant stock distinct. Use `vendor_product_variants(id,product_id,sku,barcode,attribute_values,available_quantity,vendor_price,suggested_price,weight,is_active)` and scoped `vendor_product_attributes(product_id,attribute_id,value)`. Each `vendor_product_media` row uses `id,product_id,storage_path,alt_text,media_type,display_order,is_primary,created_at`. Set application MIME, unique owned prefix keys and upload without overwrite. JPEG, PNG, WebP, AVIF, MP4 and WebM are recognized where the configured private bucket allows them. PDF belongs to verification. Multiple original files are supported. Submit only after object and media links succeed. Review preserves attempted dataset versions independently of curated publication.

`vendor_dataset_history(target uuid) → jsonb` returns newest 100 own approved-member events `{id,product_id,event,from_status,to_status,note,correction_topics,occurred_at}`. `target` is the submission UUID. Admin gallery uses media UUIDs and migration 064’s byte-stream proxy. The legacy Admin browser location RPC has no browser grant. Owners still upload and read their own permitted objects, including existing compatible linked originals in the private fallback bucket. The proxy returns original bytes with authenticated scope and no Storage location in the response.

## Catalogue fulfilment and returns

| RPC | Exact input | Output and allowed use |
| --- | --- | --- |
| `vendor_fulfilment_list` (056) | `target uuid default null,page_size integer default 25,before_created_at timestamptz default null,before_id uuid default null` | Table `id,vendor_id,order_number,status,payment_status,currency,vendor_earnings,created_at,updated_at,accepted_at,shipped_at,delivered_at,vendor_invoice_number,vendor_invoice_received_at,items,pickups,history`. Cursor requires both timestamp and ID. An exact target takes no cursor. Empty exact result for unavailable records. Verify returned Vendor against selected context. |
| `catalog_vendor_status_change` (040/042) | `target uuid,next_status text,note text default null` | Void. Permitted Vendor transitions progress through acceptance, preparation and ready for pickup. Dispatch, quality control and delivery remain Admin operations. |
| `catalog_vendor_order_message` (042/062) | `target uuid,event text,note text default null` | Void. Vendor events `stock_unavailable,preparation_delay` require a 3–2000 character note before pickup. Admin can send an optional `reminder`. Identical event within one day for the same fulfilment is deduplicated. |
| `vendor_return_record` (061) | `target uuid,side text`. Windows uses `vendor`. | `{id,reference,status,created_at,vendor_order_item_id,vendor_order_id,order_number,product_name,variant_description,quantity}`, with nullable historical references. No customer return UUID, evidence or customer identity in the Vendor result. |
| `catalog_vendor_return_response` (043) | `target uuid,response text` | Void. Exact case UUID, 3–2000 trimmed characters, current case status `requested` or `vendor_review`. Stores advice and moves the case to `vendor_review`; identical trimmed replay is a no-op. No Vendor refund, shipping or adjudication authority. |

Line entries in `items` contain `id,product_name,variant_description,quantity,unit_price,supply_price_paise,vendor_earnings,preparation_days,status,return_eligible`. `pickups` contain `id,status,pickup_scheduled_at,picked_up_at,inspection_result,dispatch_at,expected_delivery_at`. `history` contains `id,from_status,to_status,created_at`. For legacy ship/tracking rows use 057’s explicit projections under RLS, keyed by the authorized fulfilment or validated shipment. Vendor cases may use the 057 projection `id,vendor_id,vendor_order_item_id,status,reason,recommendation,created_at,updated_at`. Scope both list and exact case to the chosen account. Windows direct evidence, contact, address and internal notes reads are outside these projections.

## Notifications, reports and reviews

| RPC | Arguments | Exact named response |
| --- | --- | --- |
| `vendor_notification_inbox` (062) | `target uuid,page_number integer default 1` | `{count,unread,rows:[{id,title,body,destination,event_kind,read_at,created_at}]}`. 25 rows sorted newest then UUID descending. Account-wide membership/read state survives unapproved status. |
| `vendor_mark_notifications_read` (062) | `target uuid,notification_id uuid default null` | Integer changed unread rows. Null ID marks the selected Vendor’s inbox read. Foreign rows are outside the update. |
| `studio_vendor_notification_inbox` (062) | `target uuid,page_number integer default 1` | `{count,unread,rows:[{id,title,body,type,request_id,read_at,created_at}]}`. Approved current membership plus recipient match. Open the request in Studio. |
| `mark_inbox_read` (062) | `scope text default 'personal',target uuid default null,notification_id uuid default null` | Integer changed unread rows. Windows Studio uses `scope='studio'` and own Vendor UUID. Null ID clears that user’s Studio inbox for the selected Vendor. Personal scope leaves Vendor Studio receipts alone. |
| `vendor_inbox_preferences` (062) | `target uuid,low_stock boolean default null,reminders boolean default null` | `{low_stock,reminders,can_edit}`. Approved-member read; owner save. Omit flags for read. Flags affect future submission threshold and optional order reminder insertion. Required order, finance, verification, return, profile, support and Studio records remain available. |
| `vendor_dashboard_summary` (058) | `target uuid,start_day date,end_day date` | `{vendor_id,as_of,start_day,end_day,current,period,settlements}`. Approved membership. Current queues and balances are snapshots. The activity interval is India local time, inclusive dates. |
| `vendor_performance_report` (063) | `target uuid,start_day date,end_day date,page_number integer default 1` | Dashboard envelope plus `invoices,submission_stock,assignment_count,assignments,posted_earning_paise`. Invoice summary uses Phase 5 with date range. Current submission stock gives `units,low_stock_products,out_of_stock_products`. Record rows `{assignment_id,product_id,product_name,fulfilments,ordered_units,delivered_units,cancelled_units}` use the fulfilment creation cohort and current line outcomes. Earnings are canonical INR ledger entries by occurrence date, as an exact paise string. |
| `vendor_published_review_ratings` (063) | `target uuid,page_number integer default 1` | `{count,rows:[{product_id,product_name,review_count,average_rating,ratings:{"1","2","3","4","5"}}]}`. Own active confirmed assignments and currently published reviews. No buyer IDs, review text or order-linked fields in the Vendor projection. The storefront published review projection separately allows review text while its browser grants exclude buyer and order-line identifiers. |

Refresh inboxes on open, foreground, read and mark-all, and poll while visible if desired. Stored preferences are account-level; already delivered records retain their read state. No Vendor email or SMS switch is supported. The existing configured Studio mail relay is external. Its delivery was outside local acceptance.

`current` dashboard contains `datasets{submitted,under_review},assignments{active,pending_confirmation,unavailable_variants},fulfilments{new,preparing,ready_for_pickup},shipping{scheduled,collected_for_inspection,in_transit},open_returns,released_studio_work,quotes_awaiting_vendor`. `period` contains `fulfilments_created,deliveries_completed,returns_opened`. Settlement summaries use the exact Phase 6 response below and preserve outstanding, awaiting, processing, confirmed, disputed and deduction amounts separately. The invoice summary uses `recorded_paise,approved_paise,awaiting,corrections_requested,rejected`. Do not add invoice totals to earnings or confirmed payouts.

## Support related records (061)

`vendor_support_record_candidates(side text,supplier uuid,kind text,search text default '',page_number integer default 1) → jsonb` returns `{count,rows:[{id,label,reference}]}`, 25 per page, case-insensitive literal search capped at 120 characters. Use `side='vendor'`, approved owning Vendor, and one of `product,assignment,order,quotation,studio,return,invoice,settlement,category_request`. Candidate ownership and eligibility are rechecked during creation and ticket detail. Clear selection when Vendor or type changes. Missing or ineligible relations render as null on the conversation. For Studio the candidate UUID is the request. For an assignment ticket the optional `product_id` is supplementary. For returns the case UUID is the reference and the exact lookup is independent of bounded order history.


## Catalogue assignment and stock (047, 050)

### Assignment and stock RPCs

| RPC | Arguments and result |
| --- | --- |
| `admin_catalog_assignment_state` | `product_ids uuid[] → jsonb`. Existing summary includes current assignments. One product returns history. New assignment notes and end reason are included as row columns. |
| `admin_catalog_assignment_filter` | `mode text, supplier uuid, search text, publication text, page_number integer → jsonb`. Unchanged list filter. |
| `admin_catalog_assignment_vendors` | `() → TABLE(id uuid,store_name text)`. Current assignment supplier choices for the list filter. |
| `admin_catalog_vendor_choices` | `product_ids uuid[], search text default '' → TABLE(id uuid,store_name text)`. Select up to 100 catalogue products, one eligible vendor per batch, exact approved category eligibility on each. |
| `admin_save_catalog_assignments` | `supplier uuid, assignments jsonb → void`. Each item has `product_id, expected_assignment_id, supply_price_paise, preparation_days, customization_available, notes`. Optional `vendor_notes` is visible to the supplier. Optional `replacement_reason` is stored on the ended version and is visible to that vendor. Phase 2 Admin requires a reason for supplier or material-term changes. Older clients without a reason get a generic change label to preserve the existing RPC contract. Empty explicit vendor notes clear existing visible notes. |
| `admin_end_catalog_assignment` | `assignment uuid, reason text → void`. Records the reason, moves sellable quantities to zero while preserving reservations, and sends a vendor notice. Repeating an already ended request is a no-op. |
| `catalog_assignment_products` | `assignment_ids uuid[] → jsonb`. Existing active projection extended with terms/status and permitted own source. A vendor gets active own assignments only. Admin can still address ended rows. |
| `vendor_catalogue_assignments` | `supplier uuid, page_number integer default 1 → jsonb` as `{count,rows}`, 25 records ordered by creation and UUID. Approved members receive only this vendor's active and ended assignments. |
| `vendor_catalogue_assignment` | `assignment uuid → jsonb`. Same scoped row projection, for Vendor detail deep links including ended rows. |
| `confirm_catalog_assignment` | `assignment uuid, quantities jsonb → void`. First call accepts the current supplier terms and sets complete saleable stock for active variants. Send `[{ "variant_id":"<catalogue-variant-uuid>", "available":4 }]` with every active variant exactly once. The original full-set write remains compatible for older clients. |
| `adjust_assigned_catalogue_stock` | `assignment uuid, variant uuid, delta integer, expected_available integer, reason text, request_id uuid → jsonb`. Recommended ongoing single-variant stock mutation after confirmation. A stale available count returns `40001`. Invalid scope and ended/unconfirmed/ineligible assignments return `42501`. |
| `propose_catalog_supply_price`, `admin_review_catalog_supply_price` | `assignment uuid, price_paise integer → void`; `assignment uuid, proposal integer, approved boolean → void`. Existing single proposal behavior. Accepted price changes create a version requiring reconfirmation. |

Vendor rows include `assignment_id,product_id,product_name,category,image_path,supply_price_paise,preparation_days,customization_available,notes,created_at,confirmed_at,ended_at,end_reason,state,can_confirm,can_update_availability,originating_submission,variants`. The existing catalogue `image_path` comes from `product_images`, separate from private Vendor file records. The legacy active variant projection includes public retail price and SKU. Ended rows do not get live variant stock. The optional originating source has `id,event_id` and is present only when the current linked source belongs to the assignment vendor. Neither internal notes, staff cost/margin fields, competing supplier terms nor customer data are returned.

States are `awaiting_confirmation → confirmed → ended`. Supplier, agreed price, preparation days or customization changes create a new version awaiting confirmation and end the previous one. Supplier-visible note edits alone do not change commercial acceptance. Eligibility checks grant based on approved Vendor membership, the product's exact catalogue category and current review blockers. Ended, ineligible or unconfirmed assignments cannot receive new Vendor allocations. Existing checkout groups by assignment vendor and snapshots the supply price with the order item.

Example ongoing adjustment

```json
{
  "assignment": "<assignment-uuid>",
  "variant": "<catalogue-variant-uuid>",
  "delta": -2,
  "expected_available": 5,
  "reason": "Two units removed after physical count.",
  "request_id": "<unique-request-uuid>"
}
```

```json
{
  "assignment_id":"<assignment-uuid>",
  "variant_id":"<catalogue-variant-uuid>",
  "previous_available":5,
  "available":3,
  "movement_id":"<inventory-transaction-uuid>"
}
```

The delta applies to saleable stock under the product and inventory row locks. `quantity_reserved` is untouched. Resulting availability must remain in 0–10,000,000. The client holds the same request UUID and payload for an exact retry. An exact retry on a still-eligible assignment returns the saved result and sends no second alert. A conflicting reuse of the UUID fails. Refresh on `40001` and let the user review the changed count against their reason. The legacy blanket confirmation RPC uses absolute quantities and has no stale-count parameter. Use the new delta RPC for ongoing edits on upgraded clients.

### Seller submission and thumbnail lists

- `vendor_submission_inventory(supplier uuid,page_number integer default 1,search text default '') → jsonb`. Search by name/SKU (120 chars) and fetch 25 rows. `{count,rows}` includes submission UUID, product name, SKU, direct category and parent, supply price, parent quantity, status, submission/update dates, corrections flag, per-variant UUID/SKU/options/availability, media counts, authorized thumbnail ID and `catalogue_links`. Each link has `product_id,name,assignment_id,assignment_state`. The linked assignment fields only describe the caller's own active assignment and are nullable. The vendor still owns the originating dataset when another supplier is assigned.
- `vendor_dataset_thumbnail_locations(supplier uuid,media_ids uuid[]) → jsonb`. Accept up to 100 linked IDs from the vendor-scoped list; return only eligible `[{id,bucket,path}]` to the authorized Vendor. IDs must belong to the approved vendor and to reviewable image objects allowed by current Storage membership and prefix checks. Resolve visible thumbnails in one call and batch sign per returned private bucket. A member-prefixed file uploaded by a teammate may be unreadable by the current user under existing Storage rules. Use the vendor UUID prefix for team-readable uploads where supported. Display honest placeholders for missing and inaccessible files. Never call the Admin locator from Seller Central.

```json
{"supplier":"<own-vendor-uuid>","page_number":1,"search":"linen"}
```


## Commercial quotation commands and print (051)

### RPCs and payloads

Use `side: "vendor"` and the caller's approved `supplier` UUID from Seller Central. The server validates the party and account with current Auth membership. Use the authenticated publishable-key client. Admin operations use `side: "admin"` with role and AAL2. A quote is shared with the counterparty only after its first send.

| RPC | Authorized behavior |
| --- | --- |
| `commercial_quote_list(side text, supplier uuid default null, tab text default 'all', search text default '', from_date date default null, to_date date default null, page_number integer default 1) → jsonb` | `{count,counts,rows}`, 25 rows. Tabs `all,received,sent,draft,awaiting_vendor_response,awaiting_admin_response,revision_requested,accepted,rejected,closed`. Received/Sent follow the latest sent author relative to the caller. Draft counts include the caller's own counter-drafts. Dates are inclusive quotation dates. Search matches reference, vendor, subject, product or SKU. A Vendor must pass its own supplier UUID. |
| `commercial_quote_detail(target uuid, side text, supplier uuid default null) → jsonb` | Header identity, effective state, initiator/latest party, responsibility, revision, latest and accepted version IDs, `offer_eligible`, `versions[]`, `events[]`, `applications[]`. Versions include canonical snapshots, exact amounts, dates, shared terms and base relationship. Sent versions plus the caller's active draft are returned. Internal notes, actor UUIDs and baseline assignment IDs are excluded from Vendor responses. |
| `commercial_quote_products(supplier uuid,side text,search text default '') → jsonb` | Up to 30 eligible `{id,kind,name,sku,suggested_paise,variants:[{id,sku,name}]}` choices. `kind` is `dataset` or `catalogue`. Use search to narrow. |
| `commercial_quote_command(target uuid,supplier uuid,side text,action text,expected_revision integer,expected_version uuid,request_id uuid,body jsonb default '{}') → jsonb` | Validated mutation. Response `{id,reference,revision,state,version_id,assignment_id}`. Empty target begins a new quotation with revision 0 and null expected version. Subsequent operations require the last-read revision and latest version ID. Apply requires the accepted version. |
| `commercial_quote_review_context(target uuid,line_id uuid) → jsonb` | Admin only. Accepted version, exact supplier and line terms, variant-scope flag, eligible catalogue target IDs and the current assignment for each target. Used before explicit application. |

Example Vendor send request

```json
{
  "target": null, "supplier": "<own-vendor-uuid>", "side": "vendor", "action": "send",
  "expected_revision": 0, "expected_version": null, "request_id": "<unique-request-uuid>",
  "body": {
    "subject": "Linen shirt supply terms", "quote_date": "2026-12-18", "valid_until": "2027-01-18",
    "terms": "Pack flat", "shared_notes": "Standard packaging included",
    "tax_terms": "Price inclusion to be confirmed",
    "lines": [{ "kind":"dataset", "product_id":"<own-approved-submission-uuid>", "variant_id":null,
      "unit_price_paise":34567, "reference_quantity":1, "preparation_days":3,
      "customization":false, "notes":"Natural linen" }]
  }
}
```

Example response

```json
{"id":"<quotation-uuid>","reference":"CSQ-42","revision":1,"state":"awaiting_admin_response",
 "version_id":"<sent-version-uuid>","assignment_id":null}
```

Use the same body for `save_draft` and `send`. An Admin may add `internal_note`. Seller clients must omit it. For `request_revision`, `reject`, or `withdraw`, send `{"reason":"At least three characters explaining the decision."}`. For `accept` send an empty body. Fresh command attempts use fresh request UUIDs. Exact retries after an uncertain result keep the original UUID and payload. A successful replay returns the original result without a second mutation or notification. Conflicting payload reuse fails. On SQLSTATE `40001`, reload and ask the operator to confirm against the current offer.

### State machine

| Current state | Party and transition |
| --- | --- |
| Draft | Initiator may save privately, send first offer or withdraw. Send creates version 1 and assigns responsibility to the other party. |
| Awaiting vendor/admin response | Latest recipient may save a private counter-draft, send a counteroffer, request a revision, accept or reject. Latest author may withdraw. Counteroffer creates a new sent version and transfers responsibility. |
| Revision requested | Latest author may prepare and send a revised offer or withdraw. Acceptance is disabled until fresh terms are sent. |
| Accepted | Terminal negotiation state recording exact accepted version. Independent Admin may apply eligible accepted lines explicitly. |
| Rejected / withdrawn | Terminal. Decisions on earlier versions fail. |
| Expired | Effective state while a sent open offer is past its inclusive validity date in Asia/Kolkata. It is derived from stored state and date, with no background job. Decisions and withdrawal fail. |

Each command locks the quotation row before comparing state/revision. A send assigns the next version number under that lock. A competing accept or counteroffer starting with the same revision fails stale if the other command commits first. Acceptance rechecks product, dataset and assignment eligibility. Dates are checked server-side. Quotation date cannot be future-dated and validity cannot exceed 365 days from submission. Acceptance is independent of orders, inventory, invoice and financial ledgers.

### Agreement application and legacy coexistence

After acceptance, Admin previews the accepted line and current eligible assignment. The apply command uses `body: {line_id, product_id, expected_assignment_id}`. A catalogue line must target its exact product and original assignment baseline. A dataset line requires an active 050 provenance link for the exact approved dataset version. Admin completes missing provenance or catalogue creation manually before application. Variant-specific prices remain valid negotiable terms, but the existing product-wide supply-price schema cannot apply them. The application rejects that mapping rather than replacing it with a product-wide price.

Application calls the existing `admin_save_catalog_assignments` atomically. The current assignment is expected by UUID, and conflicting pending quick proposals must be resolved before application. A material change creates a version requiring supplier confirmation. Identical terms can reuse the current assignment and retain its confirmation. Existing reservations and historical order price snapshots are preserved. The same accepted line cannot be applied twice, and two lines in the same accepted version cannot target the same catalogue product. Quick assignment proposals remain available for ordinary assignments. A conflicting price cannot be proposed or approved through the quick path on an applicable accepted agreement or a quotation-backed active assignment. Use a new bilateral agreement or an explicit, audited assignment replacement.

### Printable document and notifications

Render a **sent version by ID** from the authorized detail response. Use only shared fields, `vendor_business` (stored as of send), Factory1800 identity, quotation reference, version number/status, dates, SKU, shared line terms, and indicative totals. Label the document **Commercial Supply Quotation — Not a Tax Invoice or Purchase Order**. Indicate acceptance only if the version equals `accepted_version`. Browser Print / Save PDF is sufficient. Admin route is `/admin/vendors/quotations/<quotation-uuid>/print/<version-uuid>`. There is no public document object, arbitrary path or Edge Function requirement. Do not render `internal_note` in any document.

New send, counteroffer, requested revision, acceptance, rejection, withdrawal and application use existing inboxes. Vendor destination is `/commercial-quotations/<quotation-uuid>`, with the version number identified in the notification text. Admin destination is `/admin/vendors/quotations/<quotation-uuid>`, with quote and version UUIDs in notification data. A changed/new assignment continues to send the 050 confirmation notification at `/assigned-products/<assignment-uuid>`. Draft actions and exact retries send no additional notice. Keep Studio `/quotes` separate.


## Category and verification interfaces (052, 056–059)

### Seller read and write RPCs

All functions are in `public` and use named PostgREST arguments. UUIDs and dates are strings in JSON. Use `side: "vendor"` in Seller requests. Send SQL null as JSON `null` where shown. Never use RPC availability as a substitute for the returned tenant, state or permission checks.

| RPC signature | JSON response |
| --- | --- |
| `vendor_category_permissions(target uuid)` | Array of `{id,name,parent_id,parent_name,approved_at,can_submit_products,can_request,request_id,request_state,document_rules}`. Each rule has `document_type`, `expiry_required`. Existing approvals can appear for inactive taxonomy. `can_submit_products` determines access. |
| `vendor_category_request_list(side text, supplier uuid default null, status_filter text default null, category uuid default null, search text default '', from_date date default null, to_date date default null, page_number integer default 1)` | `{count,counts,rows}`. Supply your vendor UUID as `supplier`. Counts contain `all,pending,under_review,corrections_requested,approved,rejected,history`. Rows have request header fields plus `business_name,store_name,category_name,parent_name,reason,ready,approved_categories`. `approved_categories` contains names. Seller projections omit `reviewed_by`. |
| `vendor_category_request_detail(target uuid, side text)` | Request header plus `vendor_name,vendor_status,allowed_actions,category,approved_categories,checklist,versions,documents,events`. Here `target` is the request UUID. |
| `vendor_category_request_command(target uuid, supplier uuid, category uuid, side text, action text, expected_revision integer, request_id uuid, body jsonb default '{}')` | `{id,reference,state,revision,version}`. `target` is a request UUID or null for `create`. `request_id` is a fresh client-generated UUID used for retries of this operation. |
| `vendor_verification_storage(target uuid)` | `{bucket,prefix,max_bytes,mime_types,can_upload}`. When configuration is absent `bucket` and `max_bytes` are null and `mime_types` is empty. |
| `vendor_register_document(target uuid, document_type text, storage_path text, request_id uuid, category_request uuid default null, replaces uuid default null)` | `{id,status:"pending"}`. Link a private object already uploaded through the signed-in Storage SDK. |
| `vendor_documents_status(target uuid)` | Array of document projections described below. |
| `vendor_onboarding_status(target uuid)` | `{id,status,store_name,business_name,onboarding_step,completed,updated_at,submitted_at,reviewed_at,remarks,submission_blockers,review_blockers,can_edit,can_upload,can_submit,bank_on_file,history}`. History records `id,created_at,action,from_status,status,note` for the latest 100 account events. |
| `vendor_submit_onboarding(target uuid, expected_updated_at timestamptz, request_id uuid)` | `{id,status,updated_at}`. Owner-only. Use the timestamp from a fresh status read after saving all onboarding data. |

For `vendor_category_request_list`, accepted filters are `pending,draft,submitted,under_review,corrections_requested,resubmitted,approved,rejected,history`. Null selects all visible states. `pending` includes submitted and resubmitted. `history` includes approved and rejected. A category filter matches the selected UUID and its immediate children. Date filters use the most recent submission in Asia/Kolkata, inclusive. Drafts without a submission date are excluded by a date range. Search accepts up to 120 characters across reference, business, storefront, category and reason. Pages have 25 entries and sort by latest activity with UUID tie-breaking.

Request header fields are `id,reference,vendor_id,category_id,previous_request,state,revision,version,submitted_at,reviewed_by,decided_at,created_at,updated_at`. The Seller response omits reviewer and actor identities. Detail `category` is `{name,parent_name}`, and `approved_categories` is an array of `{id,name}`. `checklist` includes `blockers: string[]` and `requirements: [{document_type,expiry_required,document_id,filename,expires_on,state}]`. `versions` contain `request_id,version,reason,examples,checklist,submitted_at,document_ids`. `events` contain `id,request_id,action,state,version,reason,created_at`. `documents` and `vendor_documents_status` return `id,document_type,status,filename,mime_type,size_bytes,created_at,reviewed_at,review_note,expires_on,category_request_id,replaces_document_id,replaced_by,preview_available,expiry_required`. Some values can be null and `size_bytes` is a string. Use document IDs as keys and request a URL from the signer only when needed.

#### Category lifecycle

| From | Actor and action | To |
| --- | --- | --- |
| No application | Seller `create` with `target:null`, `expected_revision:0` | `draft`, version and revision 0 |
| `draft` | Seller `submit` | `submitted`, version 1 |
| `submitted`, `resubmitted` | Admin `start` | `under_review` |
| `under_review` | Admin `corrections` with instructions | `corrections_requested` |
| `corrections_requested` | Seller `submit` with revised content | `resubmitted`, version +1 |
| `under_review` | Admin `approve` after readiness passes | `approved`, exact eligibility grant in the same transaction |
| `under_review` | Admin `reject` with reason | `rejected` |
| Latest `rejected` | Seller `reapply` using rejected request UUID and revision, or `create` for that available category | New `draft` linked through `previous_request` |

Draft request identity and scoped uploads are private. Keep unsent reason and examples in Seller form state, or use Seller-side draft persistence explicitly if desired. The server stores those fields when submitted. A draft with no submitted evidence can be resumed from the Seller list. Reapplication uses a fresh request UUID and fresh scoped uploads. Previous decisions survive, and an already-granted category or an open request prevents a new application. Read `allowed_actions` on detail. An approval also requires an empty live blocker list. Every transition increments revision. Sending a version increments the submitted version counter.

Example Seller submission after opening the draft and registering a supporting file.

```js
const { data, error } = await supabase.rpc('vendor_category_request_command', {
  target: draft.id,
  supplier: vendorId,
  category: selectedCategoryId,
  side: 'vendor',
  action: 'submit',
  expected_revision: draft.revision,
  request_id: operationId,
  body: {
    reason: 'Expand our current range into silver earrings',
    examples: 'Sterling silver studs',
    document_ids: [certificateId],
  },
})
// { id: draft.id, reference: 'CAT-52', state: 'submitted', revision: 1, version: 1 }
```

Reason is required on submit, correction and rejection, with a maximum of 2,000 characters. Examples are optional and limited to 4,000 characters. Up to 30 distinct eligible document IDs can be attached. Evidence must belong to the same vendor, be available in private Storage, and be account-wide or scoped to this request. Applicable account evidence and request-scoped uploads are included in the submitted snapshot. A vendor can submit incomplete evidence for review and receive correction instructions. Approval always uses current server-side readiness. Reuse the operation UUID and exact payload after an uncertain response. A different payload with the same ID returns `22023`. A stale revision returns `40001`. Reload detail before issuing a fresh decision. Membership, MFA and inappropriate state can return `42501`. An existing open request can return `23505`, and an approval blocked by category readiness returns `23514`.

### Verification and private documents

Admin configures type keys in Catalogue Categories or Subcategories. Required types inherit across active ancestors. Expiry-required types are also required evidence types. Current evidence is the latest matching permissible document for the type, excluding superseded rows. Account-wide documents can satisfy requirements across categories. A category-scoped file is considered for its exact category after submission, including renewal for an approved request. Rejected request evidence stays in history. The live check reports `missing`, `rejected`, `expired`, `unverified`, `expiry_required`, `unavailable` or `verified`. Approval requires verified evidence with a reviewer, an actual authorized private object and a current date where required. Expiry is inclusive in Asia/Kolkata. Document verification alone does not grant category eligibility.

1. Call `vendor_verification_storage({target: vendorId})`. Use its `bucket`, `prefix`, allowed MIME types and byte limit. The Phase 4 limit is the bucket maximum capped at 10 MiB. Supported types are PDF, JPEG, PNG and WebP, restricted by the bucket configuration.
2. Upload with the authenticated Storage SDK and `upsert:false` to a fresh key such as `<vendor-uuid>/<random-uuid>.pdf`. The baseline also accepts the uploading member UUID as prefix. Use a safe unique key with no empty or dot segments. Object metadata must contain a supported `mimetype` and positive `size` within the limit.
3. Call `vendor_register_document` using the exact uploaded key and a fresh operation UUID. Pass null `category_request` for general onboarding or account evidence. Use the request UUID for a category draft, correction or approved request renewal. Account uploads require an eligible member session in draft, pending verification, rejected or approved state. Scoped uploads require an approved account.
4. To replace a reviewed document, pass its ID in `replaces` with the same type and scope. Read the returned UUID as the next version. The previous evidence and review history remain available. To inspect a reviewed or historical document, call authenticated `POST /functions/v1/vendor-verification-document` with `{evidence_id,side:"vendor",download?:boolean}`; it returns `{signed_url,expires_in,mime_type}` for 60 seconds. Request a new URL when it expires. Keep signed URLs out of persisted form state and inbox payloads.

Admin uses the same signer with `side:"admin"` and `admin_review_vendor_evidence_dated(target uuid,evidence uuid,operation text,note text,valid_until date default null)` → void. Document operations are `verify_document`, `reject_document` and `replace_document`. Rejection and replacement require a reason and both move the reviewed record to rejected. Verification requires pending evidence or a verified historical record missing a required expiry, plus a real private object. The fresh replacement starts pending. The document review RPC retains its existing distinct audit events.


## Supplier invoice interfaces, revisions and originals (048, 053)

### Authorization

Use the shared Auth session. A Seller supplies `side: "vendor"` and requires membership in the requested vendor and an approved account. Admin uses `side: "admin"`, requires the existing Admin role and AAL2, and cannot review their own supplier. Admin can read a supplier’s submitted history even if the supplier subsequently becomes ineligible to transact. Drafts are private to their origin party. A correction draft is private to the party who first saves it. All parties authorized for the invoice can view submitted versions. Vendor projections omit Admin notes, reviewer actor UUIDs and private approval explanations. They include the correction/rejection reason, allowed actions, fulfilment references and their own earnings/settlement association. New projections omit customer identity, retail price and margin.

The six new tables enable RLS and revoke direct browser grants. The public invoice RPCs authorize each call. Storage restricts direct access to eligible invoice prefixes for new uploads and registered originals visible through an authorized draft or submitted version. No service credentials are needed for the structured flow.

### Exact RPCs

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

### Order eligibility and amount rules

- One invoice can cover up to 100 different exact order-item IDs belonging to one vendor. Select full quantities. Partial allocations, SKU matching and free-text purchase items are outside this contract.
- Each item must have a positive agreed snapshot price and quantity, an exact linked storefront order item, and a delivered vendor order in INR with a delivery timestamp. The linked storefront order must be delivered and paid in INR. The line must be delivered. Open or completed return evidence can make a parent order or vendor fulfilment ineligible according to the existing settlement return predicates. The settlement cycle and return-window age still govern when a payable is posted by the existing settlement process.
- A work order with a recorded legacy invoice is excluded. Phase 5 also prevents a legacy claim on work already allocated by the structured workflow. Active supplier invoice numbers are unique per vendor after case normalization. The old archive participates in collision checks. Drafts and rejected invoices leave the number available, subject to any other active or legacy claim.
- Drafts do not reserve items. The first accepted submission locks the relevant storefront orders, vendor orders and items and reserves each complete line. Corrections retain the last submitted allocations until successful resubmission or rejection. Resubmission switches allocations atomically. Rejection releases them. Approval retains them and revalidates the original, source identity, quantities, agreed price and eligibility. If a later return occurs, current matching can change while the approved version remains preserved.
- All new monetary inputs are integer **paise**. The supported currency is INR. Unit amounts and subtotals are nonnegative. Tax is the supplier-reported amount, with `none`, `inclusive` or `exclusive` treatment. Inclusive tax is part of the line subtotal and cannot exceed it. Exclusive tax adds to the subtotal. A signed adjustment needs an explanation when nonzero. Submitted subtotal must equal the sum of reported unit price × full line quantity. Total must equal subtotal + adjustment + exclusive tax and be positive. The API bounds entered monetary amounts at ₹90,000,000,000.00. It does not calculate statutory rates or supplier liability.
- The agreement comparison uses immutable supply snapshots, never a catalogue retail price or current assignment price. A discrepancy in line prices or total requires an Admin explanation before approval.
- Existing `vendor_transactions.amount` uses rupees. A posted `earning` row must match the exact vendor/order source `catalog:<vendor-order-uuid>`, INR, and the full delivered work-order total once converted by `amount * 100`. A matching line receives the corresponding agreed-share earnings and, when present, the existing settlement UUID/status. A supplier line reconciles to posted earnings only when its reported unit amount equals the recorded agreed unit amount. Draft and historical projections compute live eligibility/associations as of the read. Consumers should cap the sum of matched lines at the invoice amount and show the difference as **unmatched claim amount**. Settlement status is context, not an invoice-specific payment allocation.

### Commands and versions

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

### Private original workflow

1. Create the invoice first. Make a unique path `<invoice-uuid>/<signed-in-auth-uuid>/<random-uuid>.pdf`.
2. Upload the supplier-issued PDF through `supabase.storage.from('supplier-invoice-originals').upload(path, file, { contentType: 'application/pdf', upsert: false })`. Enforce nonempty PDF and maximum 15 MiB. Phase 5 verifies declared MIME, ownership, object existence and size at registration. Admin still inspects the source PDF.
3. Call `supplier_invoice_register_original({target:invoiceId, side:'vendor', object_path:path, filename:file.name})`. If registration fails or the response is lost, retry with the same values after checking upload success. An uploaded but unregistered object cannot substantiate a submitted invoice. Once registered, pass its document ID to save or submit. An abandoned upload can remain unlinked. No browser requests can overwrite or delete archived objects.
4. Read the version’s `document.available`. When the user opens the original, call the version locator then `supabase.storage.from(location.bucket).createSignedUrl(location.path, 60, { download: location.filename })` for a download. Omit the download option for preview. Refresh the authorization and URL when expired. Keep links out of persisted state, inbox messages and logs.

**Legacy Seller download** continues to call `POST vendor-catalog-invoice` with `{vendor_order_id}` and the caller bearer token. It returns `{signed_url,expires_in}` using the service-only `vendor_catalog_invoice_path(target uuid, actor uuid) → text` resolver and private `return-attachments`. It resolves the legacy order’s current slot. Structured originals have a separate invoice UUID and version contract. Existing `admin_record_catalog_vendor_invoice(target uuid, invoice_number text, attachment text, correction_reason text default null) → void` remains for the legacy slot, subject to the overlap guard. Historical legacy order slots are left in that archive and no monetary values are inferred.


## Settlements, earnings and payment advice (054)

### Exact RPC contracts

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

### Commands and posting rules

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

### Private statements and notifications

Render an authorized settlement statement from the statement RPC and download as CSV or print to PDF locally. For a recorded Phase 6 payment, create payment advice from the same projection, showing exact payment, date, method, reference and remaining balance. Fetch the statement with the current session each time. Files are produced from the scoped response with no public document URL. Treat the statement and advice as settlement records.

Admin can upload optional evidence to `catalog-settlement-proofs/<settlement-uuid>/<auth-uuid>/<random-uuid>.pdf` during processing with `upsert:false`, MIME `application/pdf` and maximum 10 MiB. The payment command verifies storage ownership, presence, metadata and settlement scope. Retry with the same uploaded object path and operation ID. Proof is available to authorized Admin through the locator after confirmation. A failed or abandoned upload can remain unlinked. Browser overwrite and deletion are blocked. Vendor users download payment advice through the scoped statement API.

Seller routes are `/settlements` and `/settlements/<settlement-uuid>`. Creation, payment confirmation, dispute opening/resolution and reconciliation notices use the detail destination. Vendor questions send an Admin inbox link to `/admin/vendors/settlements/<settlement-uuid>`. The ID links to normal role and ownership checks.


## Support commands, attachments and read state (055, 061)

### Data and authorization

Migration [202612180055_vendor_support_workspace.sql](supabase/migrations/202612180055_vendor_support_workspace.sql) reuses `vendor_support_tickets` and `vendor_support_messages`. It adds reference, origin, optimistic revision, related record identity, per-side incoming revision, and message role. The dedicated attachment metadata table links an original to the ticket and, for a reply, to its message. The read-state table keys each seen revision to the user, ticket and side. Existing `audit_logs`, `vendor_verification_commands`, `notifications` and `vendor_notifications` provide history, idempotency and inbox delivery.

Support requires membership through `vendor_users`. The same access applies to draft, pending, approved, rejected and suspended vendor accounts while their membership remains active. An approved member can link and view an independently authorized operational record. Other members can submit a plain support ticket and reply to existing conversations, including ones with hidden operational links. Admin requires the existing admin role and AAL2 and cannot act on their own supplier. Anonymous requests are denied.

Sender ID and sender role come from the verified session and authorized side. Vendor projections return role labels and shared content only. Staff user IDs, raw attachment paths and unrelated business records are absent. There is no internal-notes feature. Resolution notes and other changed-status reasons are shared with the Vendor.

Old records retain their identifiers, ticket content, messages and audit history. Roles that cannot be verified on old messages appear as `legacy`. Old attachment paths appear as a legacy-file indicator. The old Admin mutation RPC is retired for browser clients. The old Admin read RPC remains as a bounded adapter to the authorized detail response. Older Seller clients must switch from direct table writes and reads to the RPCs. Row/table grants and a trigger guard protect against the old direct-write or definer paths.

### Named RPCs and responses

Call through Supabase PostgREST. Use ISO dates and UUID strings. Seller sends `side: "vendor"` and the vendor UUID for the list, configuration and command calls.

| Signature | Response |
| --- | --- |
| `vendor_support_config(side text, supplier uuid default null)` | `{categories,priorities,states,related_types,attachment_max_count,attachment_max_bytes,attachment_mime_types}`. Category and related type objects map keys to display labels. Select only values returned by the server. |
| `vendor_support_list(side text, supplier uuid default null, search text default '', category_filter text default null, priority_filter text default null, status_filter text default null, from_day date default null, through_day date default null, page_number integer default 1)` | `{count,rows,summary}`. Each page contains up to 25 rows, ordered by descending activity with UUID tie-break. |
| `vendor_support_detail(target uuid, side text, before_message uuid default null)` | `{ticket,messages,next_before,actions,history}`. The target is the ticket UUID. Each page has up to 30 chronological messages. |
| `vendor_support_command(target uuid, supplier uuid, side text, operation text, expected_revision integer, request_id uuid, body jsonb default '{}')` | `{id,reference,status,revision,message_id}`. `message_id` is null except for a reply. |
| `vendor_support_mark_read(target uuid, side text, seen_revision integer)` | Void. Stores the greatest valid viewed revision for the authenticated actor and side. This does not update the ticket or send a notice. |

List records expose `id,reference,vendor_id,subject,category,priority,status,created_at,updated_at,store_name,unread`. Search matches reference, subject and vendor business or store name. Date filters are inclusive in Asia/Kolkata and use creation date. Summary includes `total,open,in_progress,awaiting_vendor,resolved,closed,urgent,unread` after Vendor, search, category, priority and date filters. Status filters the result rows, including the special `unread` filter. Unread is based on the latest incoming revision and the individual user’s read receipt. Legacy tickets start without a fabricated unread count.

Detail `ticket` contains the list fields plus `origin,description,revision,related,attachments`. `related` is null or `{kind,id,product_id}` where only an assignment uses `product_id`. Each attachment is `{id,filename,mime_type,size_bytes}`. Messages contain `id,body,author_role,created_at,legacy_attachment,attachments`. Supply `next_before` from one page to load the preceding page. An invalid or foreign message cursor is rejected. Display `history` as the latest 100 relevant events with `id,created_at,action,side,previous_status,status,priority,reason`. Older events remain in the audit log. `actions` contains `reply,reopen,priority,statuses` and reflects each party’s authority.

### Commands and transitions

Every command requires a fresh UUID for a new intent. An identical retry by the same user returns the committed result and creates no second ticket, message, update or notification. A different payload for that UUID returns `22023`. A stale revision returns `40001`; reload the ticket before retrying a different command. Scope or role denials return `42501`. Ineligible actions and malformed inputs normally return `22023`. Attempting to register an object key twice can return `23505`.

| Operation | Inputs and policy |
| --- | --- |
| `create` | Both sides. `target:null`, revision 0. Body `{subject,description,category,priority?,related_kind?,related_id?,attachments?}`. New tickets are open. Subject 3–160 chars and description 1–4,000 after trimming. Priority defaults to `normal` and must be `low,normal,high,urgent`. Supply both related fields or omit both. |
| `reply` | Both sides in open, in progress or awaiting Vendor. Body `{body,attachments?}`, with body 1–4,000 characters after trimming. A Vendor reply in `awaiting_vendor` automatically changes to `in_progress`. |
| `status` | Admin only. Body `{status,reason?}`. Open can move to in progress, awaiting Vendor or resolved. In progress and awaiting Vendor can move to each other or resolved. Resolved can close or reopen to open. Closed can reopen to open. Resolving, closing and reopening require a reason. |
| `priority` | Admin only while the ticket is not closed. Body `{priority,reason?}`. Priority must change to another permitted value. |
| `reopen` | Vendor only on a resolved ticket. Body `{reason}`. Opens the same ticket. Only Admin can reopen a closed ticket. Vendor can submit a new ticket for a closed matter. |

Reasons are at most 2,000 characters. Resolved and closed tickets reject replies until reopened. Expected revisions serialize changes and replies against the same ticket. Ticket history records every change of state. Reply bodies remain immutable. Read receipts use the revision rendered on screen. Refresh when returning to a conversation and poll the newest page periodically while it is open.

```ts
const { data, error } = await supabase.rpc('vendor_support_command', {
  target: null,
  supplier: vendorId,
  side: 'vendor',
  operation: 'create',
  expected_revision: 0,
  request_id: operationId,
  body: {
    subject: 'Document review follow-up',
    description: 'The corrected registration image is ready for review.',
    category: 'document_verification',
    priority: 'normal',
    attachments: [{ path: uploadedKey, filename: 'Registration.png' }],
  },
})
// { id, reference: 'VST-…', status: 'open', revision: 1, message_id: null }
```

### Attachments and signing

1. Check configuration. Each submission or reply accepts up to 4 files of at most 5 MiB each, with MIME `image/jpeg`, `image/png`, `image/webp` or `application/pdf`. Reject empty files, invalid MIME and non-basename filenames. Preserve the original filename separately in `filename`.
2. Upload through the authenticated Storage client to the private `vendor-support-attachments` bucket with `upsert:false` and the actual MIME. Use `<vendor-uuid>/<auth-user-uuid>/<scope-uuid>/<random-file-uuid>.<ext>` with canonical lower-case extensions `jpg,png,webp,pdf`. For creation the scope is the command’s request UUID. For reply the scope is the ticket UUID.
3. Send uploaded `{path,filename}` values with the command. The server validates ticket/vendor scope, actor, owner, object age, extension, MIME, size and uniqueness. Registration is atomic with creation/reply. Uploads alone create no ticket or notice. An object may be attached for 24 hours after upload. Keep the request UUID and upload keys for an exact retry. Sync registered attachment IDs from the resulting detail.
4. Preview an image or download a file by invoking `vendor-support-attachment` with `{ticket_id,attachment_id,download?:boolean}` and the same authenticated session. Response is `{signed_url,expires_in,mime_type,filename}`. The expiry is 60 seconds and PDFs always download. Open images with no referrer. Request a new link after expiry. Keep URLs out of persistent logs and app state. The function verifies the access token, then calls a service-only resolver holding the exact ticket/object identifiers. No browser RPC exposes a raw Storage locator.
5. Clients cannot overwrite, delete or list private originals. Abandoned objects remain private. For cleanup, use a separately authorized trusted maintenance job to dry-run objects older than 48 hours with no registration row in `vendor_support_attachments`. Recheck registration before deleting with the Storage API. The 24-hour attachment window prevents a late submission from registering an object past that cleanup boundary. Preserve attached originals and keep the historical metadata. No cleanup job or deletion is enabled by this phase.


## Studio invitation, quote, production and files (030–033, 036, 045–046, 062)

### Invitation, supplier quotation and revision

`studio_assignment_action(target uuid, operation text, payload jsonb default '{}') → jsonb` returns `{ "id": "<uuid>" }` for the single-assignment and quote examples below. For accept or decline the returned ID identifies the assignment. For `quote` it identifies the newly created quote version.

Every vendor response requires an owned assignment on a submitted request. Responses close when the request is `cancelled`, `rejected`, `closed`, `completed` or `in_production`, or when the assignment’s `quote_deadline` is before today. Payloads must be JSON objects of at most 65,536 bytes.

| User action | Exact operation | Payload, including UUID fields represented as JSON strings | Transition |
| --- | --- | --- | --- |
| Accept invitation | `accept` | `assignment_id` | `invited → accepted`. A repeated accept after acceptance fails the response predicate |
| Decline invitation | `decline` | `assignment_id`, optional `note` as text up to 2,000 characters after trimming | `invited`, `accepted` or `quoted → declined`. The note becomes `vendor_response` |
| Ask a question | `question` | `assignment_id`, required nonblank `note` as text up to 2,000 characters | Saves `information_request` while keeping the current status |
| Submit first supplier quotation | `quote` | `assignment_id` and the complete quote payload below | `accepted → quoted` |
| Revise supplier quotation | `quote` | Same complete quote payload. The server assigns the new version | `quoted → quoted`. Prior versions remain available |

#### Quote payload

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

#### Admin invitation and selection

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

### Quotation version history

`studio_vendor_accounts() → jsonb` returns approved vendor memberships as `[{id, name, role}]`. `studio_vendor_portal(target uuid) → jsonb` returns `{ capabilities, categories, assignments }` for the supplied vendor ID, after checking membership. Assignments include `request_id`, `latest_quote_id`, `status`, `quotes`, and permitted `files` and `production` data.

```ts
const portal = await call('studio_vendor_portal', { target: vendorId })
const assignment = portal.assignments.find(row => row.id === assignmentId)
const history = assignment?.quotes ?? []
const latest = history.find(row => row.id === assignment?.latest_quote_id)
```

`quotes` is newest version first for that assignment. Each record contains `id`, `assignment_id`, `version`, `total_paise`, `production_days`, `minimum_quantity`, `valid_until`, `estimated_completion_on`, `terms`, `created_by`, `created_at`, and `items`. The `items` object uses `manufacturing`, `material` and `customisation` as keys, with integer paise values. Version numbers are assigned per invitation. Each successful quote call appends a version, including a repeated submission while the invitation remains open. After an uncertain response, refresh the portal before retrying.

Admins can read the same supplier versions via `studio_manufacturing_admin(target uuid default null)` with the request UUID. Supplier members have no direct access through the manufacturing tables’ Admin-only select policies. Customer selling-price revisions are separate. In the request-owner/Admin workflow, `customisation_workflow_action(target uuid, operation text, payload jsonb default '{}')` uses `revise_quote` with a sent customer quotation `id` and a nonblank `note` to record the owning customer’s revision request. The quote becomes `revision_requested` and the request becomes `quotation_rejected`. Admin can prepare a new draft with `save_quote` and `source_id` referring to a previously sent customer quote on that request. This operation can clone the prior items and creates a new customer version.

#### Screens that consume the portal

`studio_vendor_portal(target uuid) → jsonb` takes the owning **vendor UUID**. The function is granted to authenticated callers and the vendor membership predicate independently requires `vendor_users.user_id = auth.uid()`, that exact vendor ID, and `vendors.status = 'approved'`. Pending, rejected, suspended and other non-approved states return `42501`. The separate `studio_vendor_accounts()` response can be used to choose an approved vendor account.

| Seller Central screen | Projection |
| --- | --- |
| Custom Requests and invitation details | Use `assignments` from the portal. The assignment includes `id, request_id, vendor_id, status, quote_deadline, instructions, share_measurements, information_request, vendor_response, vendor_fulfilment, latest_quote_id, created_at, updated_at`. It adds vendor name, capacity, fulfilment support, previous completion metrics and a compact `request` with reference, product name, category, subcategory, quantity, required delivery and closed flag. `measurements` and `files` are conditional on sharing and workflow state. |
| Quotations, quote editor and quote history | Use each assignment’s `quotes` and resolve `latest_quote_id` against quote IDs. Earlier versions use that same array. Pre-agreed prices have the usual supplier record with agreed amount in `items.manufacturing`, zero material and customization, recorded agreement in `terms`, and selected assignment. There is no separate pre-agreed-price field or vendor-facing customer `pricing_basis` in this projection. |
| Custom Production Orders, progress, QC, shipping and related settlements | Use `assignments[].production`, null until released or when cancelled. Vendor header exposes `id, stage, stages, status, released_at, fulfilment_mode, planned_delivery_date, inspection_required`. Nested `updates` and `inspections` carry their authorized files, `shipment` drops dispatch address outside vendor fulfilment, and `settlement` includes recorded vendor payments. Use the separate financial-document contract for the settlement PDF. |
| Capability profile | Use portal `capabilities` and active `categories`; use the existing capability RPC to write. |

Vendor screens use these projections and the authorized RPCs below. Manufacturing-table SELECT policies admit AAL2 Admin and exclude a vendor-only session. Request-owner tables are a separate customer path, with no vendor read grant based on an invitation. The authorized Storage exceptions are scoped to returned bucket/path metadata. Refresh the portal after mutations to reconcile current stage, version, and authorization. [032](supabase/migrations/202612120032_custom_studio_vendor_production.sql#L790) · [045](supabase/migrations/202612160045_studio_configured_price.sql)

### Configured customer price and pre-agreed supplier price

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

### Custom production actions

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

### Authorized attachments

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

#### Reserve, upload and remove manufacturing evidence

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

## Migration and platform boundary

Use the canonical Seller baseline after the Admin foundation and reconcile its actual grants before migration 023. Install the full reviewed migration order. The Vendor integration requires 047 approved operational boundaries, 048 legacy private invoice handling, 049–050 dataset and assignment projections, 051–055 quotation/category/invoice/settlement/support workflows, 056–057 browser cutover, 058 dashboard, 059 rejected correction, 060 scoped Admin account detail, 061 exact related records, 062 inbox and delivery preferences, 063 reviewed changes and reports, and 064 private Admin dataset originals. Studio requires 030–033, 036 and 045–046. A combined stack must also retain the 039–044 catalogue order, inventory and finance foundations.

An actual Windows client repository, shared Auth, private Storage and Edge runtime were unavailable for this run. Use the [deployment checklist](FACTORY1800_FINAL_DEPLOYMENT_CHECKLIST.md) and [acceptance matrix](FACTORY1800_FINAL_CROSS_PORTAL_ACCEPTANCE_MATRIX.md) for the remaining connected acceptance. Existing private Storage upload/link operations remain subject to bucket configuration and real policy verification. Vendor staff delegation, legal-identity changes, campaign proposals, tax issuance, partial/reversal payments, automatic payouts, shipping APIs and unconfigured external delivery mechanisms have no added authority in this release.

# Phase 2 Vendor catalogue source, assignment and inventory contract

Scope covers VEN-014 through VEN-017 and the stock and read-model contracts applicable to VEN-021. Phase 1 remains the intake and review workflow. Read the [Phase 1 contract](FACTORY1800_PHASE1_VENDOR_CONTRACT.md) for private uploads, corrections and approval.

## Identity and ownership

| Record | Phase 2 contract |
| --- | --- |
| `vendor_products`, `vendor_dataset_events`, `vendor_product_media` | The submission UUID belongs to its source `vendor_id`. The approval event `id bigint` has `product_id` (the submission UUID), `vendor_id`, `event='approve'`, `occurred_at` and `snapshot jsonb`. `snapshot.media[].id` is the original media reference. The linkage requires the current approved submission, its latest approval event, and selected media IDs both in that snapshot and currently authorized through the Phase 1 private resolver. |
| `catalogue_product_sources` | Internal relation with `id uuid`, `product_id uuid → products.id`, `dataset_event_id bigint → vendor_dataset_events.id`, `submission_id uuid`, `vendor_id uuid → vendors.id`, `media_ids uuid[]`, `linked_by uuid → auth.users.id`, `linked_at timestamptz`, `ended_at timestamptz`, `revision_reason text`. One unended source per catalogue product. A submission may inform multiple products. Revision closes the previous row and writes a new row and audit entry. RLS enabled, with no direct browser grants. |
| `products`, `product_variants`, `product_images` | Curated titles, images, variants and prices belong to Factory1800. Provenance holds identifiers only. Original object bytes and private object paths are absent from provenance rows. Prepared catalogue imagery remains in the existing public catalogue workflow. |
| `catalog_vendor_assignments` | `id`, `product_id`, `vendor_id`, `supply_price_paise`, `proposed_price_paise`, `preparation_days`, `customization_available`, `confirmed_at`, `assigned_by`, `created_at`, `ended_at`. Phase 2 adds nullable `vendor_notes` and `end_reason`. Assignment vendor and originating source vendor are independent. Admin-only `notes` remain in audit logs. Existing partial unique index selects one current assignment per catalogue product. |
| `inventory`, `inventory_transactions` | Catalogue stock is on-hand minus reserved. A Phase 2 delta inserts an adjustment with `variant_id`, `quantity_delta`, `reference_type='vendor_assignment'`, `reference_id=assignment UUID`, `idempotency_key='assigned-stock:<assignment UUID>:<request UUID>'`, `note` and `created_by`. An audit entry stores the original result and reason. No direct write path is granted to the vendor. |
| `vendor_order_items`, `vendor_orders` | Existing allocation snapshots include assignment ID and `supply_price_paise`. Historical fulfilments and quantities remain with their original vendor. Assignment changes affect future routing after confirmation. |
| `vendor_product_variants`, `vendor_inventory_movements` | Separate submission quantities and movement history. Continue using existing editable-state variant forms and authorized parent stock adjustments. Reviewed variant specifications remain protected. Current operational catalogue availability belongs to catalogue inventory. |

Money in assignment payloads and checkout snapshots is integer **paise**. The submission's `vendor_price` is decimal INR major units. Preparation time is whole days (0–365). All stock quantities are whole units.

## Admin provenance operations

- `admin_catalogue_source_options(submission uuid) → jsonb` returns `{event_id,approved_at,media}`, or null for an unavailable/unversioned approved source. Event IDs are decimal strings in responses to preserve 64-bit precision. The media projection carries Phase 1 metadata and IDs. It omits private signing paths.
- `admin_catalogue_sources(product uuid default null, submission uuid default null) → jsonb` requires exactly one argument. Lists current and ended source links and includes catalogue name, source vendor name, approved event date, reference identifiers and a current assignment summary where one exists.
- `admin_link_catalogue_source(product uuid, submission uuid, approved_event bigint, selected_media uuid[], expected_source uuid, reason text default null) → uuid` requires an independent Admin with AAL2 for the source vendor and the prior source vendor on replacement. Locking and current-source comparison prevent a stale selection from overwriting another Admin's revision. Choose 1–100 distinct authorized originals. Supply a reason on revision and the exact current source row identity as `expected_source`. For the initial link pass null. Same current version and same media set is idempotent when the current source ID is supplied. An obsolete expected ID returns `40001`. Existing products without a source stay valid. Older approved submissions without a recorded approval event need an approved workflow to obtain a version. Phase 2 does not synthesize that record.

Example initial link

```json
{
  "product": "<catalogue-product-uuid>",
  "submission": "<vendor-submission-uuid>",
  "approved_event": "42",
  "selected_media": ["<approved-media-uuid>"],
  "expected_source": null
}
```

Manual creation from a submission opens the existing editor with the source UUID carried as navigation context. Admin supplies content, retail price, variants, prepared images and publication choice. Saving a product or recording provenance does not transfer files, confirm supply, publish on its own, or create a purchase or customer order.

## Assignment and stock RPCs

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

## Seller submission and thumbnail lists

- `vendor_submission_inventory(supplier uuid,page_number integer default 1,search text default '') → jsonb`. Search by name/SKU (120 chars) and fetch 25 rows. `{count,rows}` includes submission UUID, product name, SKU, direct category and parent, supply price, parent quantity, status, submission/update dates, corrections flag, per-variant UUID/SKU/options/availability, media counts, authorized thumbnail ID and `catalogue_links`. Each link has `product_id,name,assignment_id,assignment_state`. The linked assignment fields only describe the caller's own active assignment and are nullable. The vendor still owns the originating dataset when another supplier is assigned.
- `vendor_dataset_thumbnail_locations(supplier uuid,media_ids uuid[]) → jsonb`. Accept up to 100 linked IDs from the vendor-scoped list; return only eligible `[{id,bucket,path}]` to the authorized Vendor. IDs must belong to the approved vendor and to reviewable image objects allowed by current Storage membership and prefix checks. Resolve visible thumbnails in one call and batch sign per returned private bucket. A member-prefixed file uploaded by a teammate may be unreadable by the current user under existing Storage rules. Use the vendor UUID prefix for team-readable uploads where supported. Display honest placeholders for missing and inaccessible files. Never call the Admin locator from Seller Central.

```json
{"supplier":"<own-vendor-uuid>","page_number":1,"search":"linen"}
```

## Notifications and UI requirements

| Event | Route or direct action |
| --- | --- |
| New assignment, changed terms, visible assignment note updated | `/assigned-products/<current-assignment-uuid>`. Open own detail, show terms and notes, accept and enter availability for every active variant. |
| End or replacement | `/assigned-products/<ended-assignment-uuid>`. Show closed history and permitted reason. Hide stock mutation controls for closed versions. |
| Admin adjusts vendor-submission stock | `/products/<vendor-submission-uuid>`. Open the vendor submission and its existing movement history. Admin catalogue stock permissions remain unchanged. |
| Vendor confirms or changes catalogue stock | Admin notification URL `/admin/products/<catalogue-product-uuid>/edit`. Application form source and supplier section and existing assignment workspace provide access. |
| Phase 1 corrections | Continue supporting `/products/<vendor-submission-uuid>` with dataset history and original file handling. |

Implement Seller route aliases if the Windows app uses different routes. Compute actionable controls from the shared scope and state. Never infer permission from navigation or a notification alone.

## Migration and acceptance checklist

Load the canonical Seller baseline and Admin migrations through 050 in a clean disposable or approved staging environment. `039/040` supply assignment, inventory, checkout and Vendor notification destination contracts. `047` tightens Vendor scope and `049` supplies approved dataset events. `050` depends on 049. Both 048 and 049 have schema objects on the linked backend while their IDs were absent from its history. Compare full definitions, grants, and migration contents separately before an authorized reconciliation. Do not use a bulk push to resolve that state.

1. On staging configure a private dedicated product-media bucket and approve the exact accepted MIME types and byte limit. The 029 resolver supports JPEG, PNG, WebP, AVIF, MP4 and WebM, subject to Storage limits and configured MIME allowlist. At the linked read-only check the **dedicated** setting was unset. The private document fallback allowed PDF/JPEG/PNG/WebP with a 10 MiB cap. The product-media resolver excludes PDF. Treat these as observed settings, not the intended production bucket policy.
2. With two approved Vendors and an AAL2 Admin, verify Phase 1 real original upload, signed preview/download hashes and correction/resubmission. Take an approved event with linked originals. Use the manual draft editor, link existing catalogue identity explicitly, replace the source and see older links. Check unpublished status, no added public images, no orders and no foreign evidence access.
3. Assign individual and batch products, accept with full active variant counts, change terms and reconfirm. Replace and end a supplier with reasons. Check Vendor notice deep links, readable ended history, and no other vendor's source, current stock or terms leaked to the previous vendor.
4. On confirmed catalogue inventory, retry a stock move with its request UUID, test stale-value denial after reservation, and race an authorized adjustment against checkout in both lock orders. Check historical order supply-price snapshots and reserved units. Place one-, two-, three- and four-line checkouts with both same-vendor and cross-vendor mixes. Confirm vendor-specific lines only and verify no checkout when current assignment is unconfirmed or ineligible.
5. Keep approved-event IDs and selected media IDs as metadata references. Validate binary retention separately before making any claim that private original contents are archived permanently.

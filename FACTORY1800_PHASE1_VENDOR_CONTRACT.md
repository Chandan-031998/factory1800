# Phase 1 Vendor product datasets and originals

This contract covers VEN-009 through VEN-013. Admin entry points are `/admin/vendors/products`, `/admin/vendors/inventory` and `/admin/vendors/products/:id`. The Seller Central repository owns the supplier upload, editor, inbox and resubmission UI. The shared backend records dataset decisions under the vendor product UUID. Factory1800 staff use those datasets to prepare and manually create customer-facing listings, set retail prices and separately assign the curated products.

## Shared records

| Relation | Fields used and ownership |
| --- | --- |
| `vendors`, `vendor_users` | `vendors.id, store_name, status`, `vendor_users.vendor_id, user_id`. Operational Seller access requires an approved account and membership through Auth. |
| `vendor_products` | `id, vendor_id, category_id, name, slug, sku, brand, short_description, description, vendor_price, suggested_price, available_quantity, low_stock_threshold, submitted_at, updated_at, approval_status, approval_notes, approved_by, approved_at, marketplace_price_paise, primary_image_path`. Supply and suggested prices are decimal INR major units. Historical `marketplace_price_paise` remains minor units and is retained. `primary_image_path` helps identify a legacy record lacking linked originals. It is excluded from the Admin projections and never used for signing. The current linked table has no preparation-time field. |
| `vendor_product_variants` | `id, product_id, sku, barcode, attribute_values, available_quantity, vendor_price, suggested_price, weight, is_active`. `product_id` is the vendor submission UUID. Use `attribute_values jsonb` for option keys such as colour, measurements, and size. Active variant stock is summarized independently of the parent quantity. |
| `categories`, `category_attributes`, `vendor_product_attributes` | `categories.id,parent_id,name,is_active`. Attribute values are `vendor_product_attributes(product_id,attribute_id,value jsonb)`, joined with `category_attributes.id,attribute_key,name,unit` and requirement rules. Use intended taxonomy/configured attributes for material, dimensions, colour and other specifications. |
| `vendor_product_media` | `id uuid, product_id uuid, storage_path text, alt_text text, media_type text, display_order integer, is_primary boolean, created_at timestamptz`. Supply `image` or `video` for the existing classification and matching object MIME metadata. Set a meaningful `alt_text`, stable order, and one primary image when possible. Admin prioritizes primary authorized image, then display order, then UUID. |
| `storage.objects`, `storage.buckets`, `website_settings` | Exact object match uses `storage.objects.bucket_id,name,metadata`. The optional `user_metadata` keys support original filename and dimensions. The settings keys `vendor_product_media_bucket` and `vendor_document_bucket` are private `website_settings` entries. |
| `vendor_inventory_movements` | `id,product_id,variant_id,quantity_delta,reason,created_at` from existing Admin detail. This is supplier submission inventory. The curated catalogue uses `catalog_vendor_assignments`, `product_variants` and `inventory` through the existing assignments workflow. |
| `vendor_dataset_events` | New internal table. `id bigint`, `product_id uuid`, `vendor_id uuid`, `event text`, `from_status text`, `to_status text`, `note text`, `correction_topics text[]`, `actor_id uuid`, `occurred_at timestamptz`, `snapshot jsonb`. The table has RLS enabled and no browser grants. It retains events independently of the editable submission. Submitted, resubmitted, review-start and approval events snapshot the product, variants, attributes and media identities without object paths. File bytes are not versioned by this snapshot. |
| `audit_logs`, `vendor_notifications`, `notifications` | Decisions continue to write existing audit action and status fields. New audit rows include `correction_topics` and `dataset_event_id`. Vendor notices use `vendor_id,title,body,destination`. The existing submit trigger sends Admins to `/admin/vendors/products/:id`. |

## Private upload and media access

1. Use a configured, unversioned private media bucket approved by the backend settings rules. Select the vendor/account using Auth membership. Store a safe relative object path beginning with the **vendor UUID or the authenticated uploader's UUID** followed by a slash and a unique filename. Example `<auth-user-uuid>/dataset/<vendor-product-uuid>/<random-uuid>-front.png`. Never pass Storage URLs, leading slashes, traversal segments, or nested double slashes as `storage_path`. Use unique immutable keys and upload with upsert disabled.
2. Upload the original bytes and correct Content-Type, then write a linked `vendor_product_media` row for the Vendor's editable product. Use object upload metadata `original_filename`, `width`, `height` where available with the latter measured from the original. Storage metadata supplies `mimetype` and `size` in bytes. For width and height Admin first uses object metadata then user metadata. The filename defaults to the last safe object key segment if original filename metadata is absent. Only the basename should be supplied as original filename. Verify upload and linking separately, and treat a failed link as an incomplete upload. Resubmit after all originals are linked. Existing object and product locks apply during review and approval. Add a fresh object for corrected bytes.
3. The existing resolver accepts **JPEG, PNG, WebP, AVIF, MP4, WebM** (`image/jpeg`, `image/png`, `image/webp`, `image/avif`, `video/mp4`, `video/webm`). The effective upload limit and accepted types are also subject to the chosen bucket's `file_size_limit` and MIME list, plus project Storage limits. Validate the actual bucket setting before exposing upload options. The linked document bucket is private, permits **10 MiB** and allows PDF, JPEG, PNG and WebP. PDF is verification evidence and is excluded by the product-media MIME rule. Dedicated media was unset at audit time. Existing compatible images may resolve through the document-bucket fallback. Scope future Vendor uploads to a deliberately configured private media bucket; video uploads need a bucket policy allowing their MIME types.
4. The unchanged 029 resolver prefers the configured dedicated bucket. The fallback excludes paths used for Vendor verification documents or bank documents. It checks exact object name, MIME and vendor/member prefix. A legacy path, missing object, unsupported MIME, stale membership prefix, evidence collision or unsuitable private bucket cannot yield a signed URL. Use the gallery reason and reviewable counts to triage missing media. Do not infer originals from legacy paths or backfill unverified links.
5. Admin resolves linked media IDs in one authorized batch, signs by bucket (60 seconds), triggers the list request as the results approach the viewport, and uses lazy image loading. Signed previews are memory-cached per Admin user with a 45-second freshness interval. Full-screen preview can explicitly refresh after expiry. Images use the existing object without render transformation. Browser downscaling is visual only. Individual original downloads reacquire the file location and use authenticated private Storage GET without transform. ZIP downloads store original bytes in the archive, with original entry names made safe and unique and a `dataset.json` manifest mapping media UUID to entry. Products/Inventory **Download images** packages authorized images; detail offers all authorized images and videos. ZIP limit is 100 files and 100 MiB of original bytes. If a previously authorized original becomes unavailable during preparation, the download fails visibly.
6. Admin list/gallery/detail/locator/review RPCs require Admin and AAL2. The locator accepts linked media UUIDs, never arbitrary paths. Storage RLS independently authorizes the signed link or direct authenticated download. Vendor history checks approved Vendor membership and returns neither reviewer UUIDs nor snapshots. Existing restrictive policies, bucket privacy, evidence-preservation rules and owner grants are preserved.

## RPCs

| RPC (public schema) | Return and behavior |
| --- | --- |
| `admin_vendor_dataset_list(q text default '', supplier uuid default null, category uuid default null, review_status text default null, stock text default null, images text default null, page_number integer default 1)` | `jsonb` object `{count,rows,vendors,categories}`. 25 rows per page, up to 120 search characters. Rows contain vendor/product info, direct category/parent labels, stock, unit supply price, variant summary, status and submission/update timestamps, and `media: {linked_count,image_count,available_images,available_count,thumbnail_id,state}`. `corrections_requested` indicates a draft with latest correction event. Filter stock with `available/out/low`, images with `available/missing` (at least one/zero resolved image) and category by selected direct category or its parent. Facets contain `{id,name}`. |
| `admin_vendor_dataset_detail(target uuid)` | `jsonb` existing `admin_vendor_product_detail` response plus `parent_category,media_state,history`. History merges legacy Admin audit with the new event ledger, latest 100. Includes `event,from_status,to_status,actor_id,occurred_at,note,correction_topics` and ID. Snapshots remain internal. |
| `admin_vendor_dataset_gallery(target uuid)` | `jsonb` array. Each projection has `id,primary,label,available,type,filename,size,width,height,unavailable_reason`. Numeric object metadata uses nullable text. Reasons include `invalid_path`, `bucket_unconfigured`, `private_object_unavailable`. This endpoint yields no signing paths. |
| `admin_vendor_dataset_media_locations(media_ids uuid[])` | `jsonb` array of `{id,bucket,path}` for currently eligible IDs. Unresolved IDs are absent. Up to 100 UUIDs; empty array returns empty results. Phase 1 uses existing resolver and Storage policy checks. |
| `admin_review_vendor_dataset(target uuid, operation text, note text, correction_topics text[], expected_updated_at timestamptz)` | `void`. Pass the last-read exact timestamp; stale review gets `40001`. No retail price in this action. Reasons up to 2,000 characters, required except Start review. Corrections select one or more codes from `images,specifications,price,variants`; pass empty array for other operations. |
| `vendor_dataset_history(target uuid)` | `jsonb` array of newest 100 Phase 1 events for approved owning membership. Includes `id,product_id,event,from_status,to_status,note,correction_topics,occurred_at`. Foreign, unknown and unapproved scope receive `42501`. No lazy migration/backfill for pre-Phase 1 Vendor history. Latest legacy decision remains on the product where populated. |
| Existing `admin_review_vendor_product(target uuid, operation text, note text, price_paise integer default null)` | `void`, same signature. Calls shared logic and still supports the legacy optional explicit price. The new Admin UI uses the dedicated price-free version. Existing approved products and their historical values are preserved. |
| Existing `admin_vendor_product_detail(target uuid)`, `admin_vendor_product_media(target uuid,evidence uuid default null)`, `admin_vendor_operational_list(resource text,target uuid default null,q text default '',page_number integer default 1,page_size integer default 25)` | The existing contracts remain available. The two dataset Admin grids use the new enriched list projection. Existing stock adjustment remains `admin_adjust_vendor_inventory(target uuid,delta integer,reason text)`. |

Admin correction request example

```json
{
  "target": "00000000-0000-4000-8000-000000000101",
  "operation": "corrections",
  "note": "Upload the uncropped rear photograph and confirm all size options.",
  "correction_topics": ["images", "variants"],
  "expected_updated_at": "2026-12-17T08:00:00.512348+00:00"
}
```

Vendor history request and representative response

```json
{"target":"00000000-0000-4000-8000-000000000101"}
```

```json
[{
  "id": 42,
  "product_id": "00000000-0000-4000-8000-000000000101",
  "event": "corrections",
  "from_status": "under_review",
  "to_status": "draft",
  "note": "Upload the uncropped rear photograph and confirm all size options.",
  "correction_topics": ["images", "variants"],
  "occurred_at": "2026-12-17T08:05:00+00:00"
}]
```

Gallery and signing example

```json
[{
  "id": "00000000-0000-4000-8000-000000000104",
  "primary": true, "label": "Front", "available": true, "type": "image/png",
  "filename": "front.png", "size": "1048576", "width": "1200", "height": "1800", "unavailable_reason": null
}]
```

Call the locator with `{"media_ids":["00000000-0000-4000-8000-000000000104"]}`. For an authorized match the response shape is `[{ "id":"<media uuid>", "bucket":"<private bucket>", "path":"<authorized object key>" }]`. Use the regular authenticated client for the Storage calls.

## Seller Central review flow and inbox

| Operation | Transition and Vendor UI behavior |
| --- | --- |
| Submit dataset | Save the product and child rows while editable. Transition the owning `vendor_products.approval_status` to `submitted` through Seller's existing authenticated write path. Existing readiness checks set the submission date and require eligible Vendor/category. The new DB trigger records a submitted or resubmitted event and snapshot. Existing inbox trigger alerts Admin. |
| Start review | `submitted → under_review`. Lock product edits as today. Show event and time. |
| Request corrections | `submitted/under_review → draft`. Show **Corrections requested** for a draft whose latest history event is `corrections`. Show codes and reason, focus the relevant editor/upload sections, and offer existing Submit for review after changes. Upload new file versions and update affected linked rows before setting `submitted`. A later submission records `resubmitted`. |
| Approve dataset | `under_review → approved` with reviewer and time. Requires positive supply price, eligible account/category, usable originals and required product/variant attributes. No retail pricing step or order side effect. |
| Reject, deactivate or archive | `submitted/under_review → rejected` with reason. `approved → inactive`; from approved, inactive or rejected, Archive sets `archived`. Retain decision and history display. |

Map Vendor notification destination **`/products/<vendor_product_uuid>`** to the existing Seller product detail/editor or provide a route alias. The Windows app's current route is unverified. On open, show the current owning submission and call `vendor_dataset_history`, with current status/eligibility determining editor access. A notice never confers permission to read a foreign product. No Realtime dependency is introduced.

## Migration prerequisites and reconciliation

The Seller baseline is external to this repo. On disposable/staging infrastructure load canonical Seller tables and policies, then regular Admin migrations. Phase 1 depends on 023–029, including private bucket compatibility and product/reference guards, 040 for the Vendor inbox destination column, and 047 for approved operational membership. It does not call the invoice resolver from 048. Keep the normal migration sequence in a clean environment. On linked production, the history matched 001–047; 048 is unrecorded while its invoice resolver is already present. Compare the local/deployed definition and grants and establish ownership of that out-of-band schema change before a separately authorized history reconciliation. Do not run a bulk migration push against that discrepancy. Review [049](supabase/migrations/202612170049_vendor_product_datasets.sql) and validate it against disposable/staging first.

## Seller acceptance and Phase 2 input

- Use two approved isolated Vendor accounts, an unapproved account and an MFA-enabled Admin. Upload two originals and a supported video through the real Seller UI. Confirm vendor/member prefix, MIME, correct product links, stored-byte hash, primary ordering, dimensions and original names. Confirm list, full-screen view, single download and ZIP bytes on Admin.
- Insert local fixtures for no links, invalid ownership, orphaned object and legacy primary hint. Confirm honest unavailable states and no signing of invalid media. Test an expired signed URL, refresh, unauthenticated, AAL1 and foreign Vendor requests. Confirm own Vendor history and denied foreign history.
- Start, request each correction topic, read deep link and reason in Seller, replace missing photos/correct specs, resubmit and approve with only a supply price. Confirm the new history entries and that catalogue, procurement and customer orders were not created. Repeat while another operator saves to exercise stale-review protection.
- VEN-014 requires a separate Admin-only provenance link from an approved vendor submission/version and selected original media identities to the manually created `products.id`, audited actor/time and explicit vendor assignment using existing catalogue workflow. Agree which approved metadata and exact source file versions must be retained, including revisions and reassignment. Phase 1 snapshots can supply the review identity; Phase 2 still needs a provenance FK or mapping and an approved-source selection UI. File-byte archival policy and retention remain decisions for that phase.

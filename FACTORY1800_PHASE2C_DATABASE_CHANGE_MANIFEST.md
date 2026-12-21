# Factory1800 Phase 2C database change manifest

Apply migrations in version order after 076. The existing files, data histories and purchase snapshots are preserved. The 070 role enum migration commits before 071, as before.

| Version | Objects and behaviour |
| --- | --- |
| [077](supabase/migrations/202612210077_core_customer_account.sql) | Adds `manage_my_address` and `my_storefront_order_detail`. Address writes now pass through the owner RPC and use a per-buyer transaction lock. The existing unique partial index remains the second line of enforcement. The order projection returns snapshot and safe Phase 2B tracking fields. |
| [078](supabase/migrations/202612210078_core_catalogue_visibility.sql) | Adds catalogue ancestry and visibility helpers and a category cycle trigger. Restrictive catalogue policies preserve staff visibility of unpublished products and enforce visible category ancestry for buyers. Updates `search_catalog` with the same signature and `catalog_product_routable` so checkout applies the active taxonomy rule. |
| [079](supabase/migrations/202612210079_core_content_publication.sql) | Adds synchronized generic content publish timestamps and protects the established legal slugs against browser writes. The legal publisher remains the trusted path. Existing generic published records missing a date are backfilled using their stored update time. |
| [080](supabase/migrations/202612210080_core_product_editor.sql) | Adds atomic product save, status changes, draft copy, image mutation and primary image RPCs. Conditional stock changes use the AAL2-guarded `adjust_inventory` with locked current inventory, preserve reservations and leave vendor-managed stock with the vendor. Adds publication checks, normalized SKU checks for new/changed codes, and referenced-object protection in Storage. |
| [081](supabase/migrations/202612210081_core_admin_workspaces.sql) | Adds scoped list/detail RPCs for orders, customers and inventory, atomic collection and draft bundle component saves, a browser bundle publication gate and restrictive MFA write policies for edited catalogue, marketing and content records. Generic resource lists use PostgREST ranges and existing RLS. |

## Compatibility and recovery

- Checkout RPC signatures, Phase 2A idempotency and quote calculations, shipping settings, Phase 2B stock operations, vendor assignment tables, existing invoice documents, and Studio payment and manufacturing contracts remain in place. Catalogue eligibility now includes the existing active taxonomy, and authenticated address writes use the new RPC.
- A failed SQL product save rolls back catalog, image links, stock movements and memberships. An uploaded asset awaiting linkage may survive an interrupted or unconfirmed request. Compensation removes only newly staged unreferenced objects. Current product and historical order image paths are protected, and deletion of an image link does not delete the associated asset.
- Before a staging rollout, compare the applied versions through 076, deploy the matching browser application with 077–081, and refresh the PostgREST schema cache. Verify role claims and audit actual Storage policies and metadata. The old browser address writer will be denied once 077 is applied, so stage the application and database changes together.
- Use forward fixes for failed acceptance. Reconcile failed product assets against Storage and image links without touching referenced files. Keep legacy orders, payments, invoices, vendor records, and the platform pilot state intact. Regenerate the existing SEO snapshot after an authorized rollout; no new indexable route was added for private order detail.

Local replay uses PostgreSQL with a synthetic Auth/Storage fixture. Production migrations and real Supabase staging were not performed.

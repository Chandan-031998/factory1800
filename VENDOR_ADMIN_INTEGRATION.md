# Factory1800 vendor admin integration

The existing admin sidebar now places **Vendor Management** between Sales and Marketing. It uses the existing admin shell, route guard, maroon styles and scroll behaviour. The group opens on vendor routes and starts collapsed elsewhere. The pending badge comes from submitted `pending_verification` and `under_review` records. The main dashboard includes a compact Vendor Overview tied to the same database.

## Routes and scope

All routes are under `/admin/vendors` and require the existing Admin role. The vendor RPCs additionally require an MFA-authenticated Supabase session.

| Relative route | Functionality |
| --- | --- |
| `/`, `/approvals`, `/:id` | Search and paginated directory, status/category/business/date filters, CSV and Excel-compatible XML exports, review queue, owner and business information, addresses, masked bank profile, agreements and audit history. Profiles link out to vendor-filtered operational records. |
| `/dashboard`, `/reports` | Actual vendor status, category selection, product, order, settlement and revenue summaries with a date range for period metrics. |
| `/documents`, `/categories` | Document and category queues and profile review actions. Configured private files support short-lived previews and downloads. Category-specific document keys and dynamic product attributes are maintained through the existing Categories and Subcategories editors. |
| `/products`, `/products/:id`, `/inventory` | Vendor submissions, specifications, variants, stock movements, audited product-level stock adjustments, private media review, product review and protected final price. Submission approval is separate from storefront publication. |
| `/orders`, `/orders/:id`, `/shipping`, `/returns` | Read existing vendor orders, order lines, fulfilment history, shipping and return cases. |
| `/custom-requests`, `/quotations`, `/commissions`, `/settlements`, `/promotions` | Search and page through existing Seller Central records. |
| `/support`, `/support/:id` | Read threads, reply, assign priority, resolve and close tickets through shared tables. |
| `/settings` | Configure the existing dedicated private document and draft media buckets after the Seller Central upload contract has been confirmed. |

Purchase Orders is shown as unavailable in the sidebar. The linked schema exposed no purchase order relation or established seller portal contract for it.

## Migration review

The existing storefront and Seller Central use the same Supabase project. The five migration files numbered 023–027 extend the existing tables with review metadata, admin-only access and server-side writes. They depend on the already-existing Seller Central schema documented in [the database mapping](VENDOR_DATABASE_MAPPING.md). A fresh storefront-only database needs the original Seller Central migrations before these files. Compare migration history with the target before applying.

The existing `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY` remain the frontend settings. No browser service key or new authentication role is required. Use an administrator with existing MFA. Configure the actual, dedicated private bucket IDs through Vendor Settings after verifying how Seller Central uploads and stores object keys. Required object paths are relative and start with the vendor ID or a linked vendor user ID. For each category that requires particular document types, use the keys emitted by Seller Central.

## Remaining integration

The linked project contained one submitted vendor and no linked address, document, category, bank or agreement records for that account. It also had no dedicated Seller Central storage buckets. After migration review, the immediate available workflow for that record is to start review and request corrections. Seller Central must persist the missing records and resubmit before an admin can approve it.

Seller Central source and integration guides were unavailable. Its actual upload flows, agreement-version checks, correction resubmission and status refresh need confirmation. The database does not publish vendor status over Realtime. The portal can read its updated account through its member policy and should invalidate its existing vendor query after a review transition or refetch on focus or reload. Verify the actual query and permissions with an isolated seller account.

The current integration stops at vendor product moderation. Matching reviewed submissions to public catalogue variants, publishing reviewed media, stock reservation across the storefront and vendor ledgers, multi-vendor checkout allocation and settlement reconciliation are outstanding. The operational views list existing data. Procurement, shipping writes, dispute resolution, promotion activation, commission rules and payout workflows need their application contracts and isolated end-to-end tests.

## Category and Storage rollout

Migration 028 adds server-side category readiness, document expiry, correction notices, and owner-scoped private Storage policies. Follow the [Seller Central setup and migration reconciliation guide](VENDOR_SELLER_CENTRAL_SETUP.md) for the approved sequence, the two existing private settings, and the isolated tests.

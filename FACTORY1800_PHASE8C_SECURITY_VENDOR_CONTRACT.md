# Factory1800 Phase 8C-1B Seller security contract

The following contracts replace direct browser access to fulfilment, bank and verification data. Use the user's normal authenticated session. SQL checks the active membership or account owner and resolves persisted record ownership. An ID supplied by the browser is a lookup key.

## Fulfilment

```sql
public.vendor_fulfilment_list(
  target uuid default null,
  page_size integer default 25,
  before_created_at timestamptz default null,
  before_id uuid default null
)
```

Call without `target` for a page, or with the Vendor order UUID for detail. Approved members can read their own tenant's work. A valid foreign or missing target returns an empty result. An authenticated user without an approved membership gets `42501`. Pages are ordered by `created_at DESC, id DESC`; send both values from the last row for the next page. Page size is 1–100. The cursor applies only to list calls. A malformed pagination request gets `22023`.

The response is an array of typed records.

| Fields | Type and meaning |
| --- | --- |
| `id, vendor_id` | UUIDs. Use `id` for fulfilment actions, order links and legacy invoice download. |
| `order_number, status, payment_status, currency, vendor_invoice_number` | Text. `order_number` is the readable reference. Legacy invoice number is nullable. |
| `vendor_earnings` | Numeric rupees. |
| `created_at, updated_at, accepted_at, shipped_at, delivered_at, vendor_invoice_received_at` | Timestamps with timezone. Milestone and invoice values can be null. |
| `items` | JSON array with `id` UUID, `product_name`, `variant_description`, `status` text, `quantity` integer, `unit_price` and `vendor_earnings` numeric rupees, `supply_price_paise` integer or null, `preparation_days` integer or null, and `return_eligible` boolean. The price is the order snapshot. Preparation days come from the associated historical assignment row if one exists. |
| `pickups` | JSON array of Factory1800 parcels with `id`, `status`, `pickup_scheduled_at`, `picked_up_at`, `inspection_result`, `dispatch_at` and `expected_delivery_at`. The Seller's own pickup address remains in `vendor_addresses`. |
| `history` | JSON array of `id`, `from_status`, `to_status` and `created_at`. |

Continue to use `catalog_vendor_status_change(target uuid, next_status text, note text default null)` and `catalog_vendor_order_message(target uuid, event text, note text default null)` for mutations. Keep the existing advisory return command `catalog_vendor_return_response(target uuid, response text)`. Customer shipment tracking remains on the storefront's existing customer-scoped RPCs. The Seller's legacy invoice download still invokes `vendor-catalog-invoice` with `{vendor_order_id}`.

## Banking

```sql
public.vendor_bank_accounts_status(target uuid)

public.vendor_save_bank_account(
  target uuid,
  account_id uuid,
  expected_revision uuid,
  holder_name text,
  new_bank_name text,
  account_number text,
  ifsc_code text default null,
  branch text default null
)
```

The read accepts the Vendor account UUID and applies the Phase 4 membership/creator check, including eligible non-approved accounts. It returns zero or more records with `id uuid`, `bank_name text`, `masked_account_number text`, `status text`, `account_on_file boolean`, `created_at timestamptz` and `revision uuid`. A mask contains at most the last four digits. The command returns the same projection for the saved row.

The creator must hold the owning membership and the account must be in draft, pending verification, rejected or approved state. Supply `account_id: null` and `expected_revision: null` for initial creation. Replacements must send the returned account ID and revision. `40001` means refetch the account and let the owner review before retrying. An existing account prevents a second creation. The owner enters the account number anew for replacement. Provide 6–18 digits, a holder and bank name, and an optional IFSC and branch. Omit an unspecified IFSC or send null. Save clears the old verification association from the active row and resets verification to `pending`.

The number is write-only. Send it over the authenticated HTTPS RPC and discard it from client form state after saving. Keep it out of logs, analytics, browser storage, URLs and error reporting. `55000` indicates secure maintenance is unavailable because the server prerequisite is incomplete. Treat that as a temporarily unavailable bank form. Keep the existing Admin evidence review and external payment controls. Seller and Admin browser callers receive no payment credential or ciphertext from this API. Existing stored values remain readable only to entitled trusted database operations. The new format is `pgp-v1` ciphertext and requires service-side compatibility review for any existing payment consumer before activation.

## Verification evidence

Continue using the Phase 4 `vendor_onboarding_status(target uuid)`, `vendor_documents_status(target uuid)`, `vendor_verification_storage(target uuid)`, `vendor_register_document(target uuid, document_type text, storage_path text, request_id uuid, category_request uuid default null, replaces uuid default null)` and `vendor_submit_onboarding(target uuid, expected_updated_at timestamptz, request_id uuid)` contracts. Use the returned upload prefix and private bucket to upload, then register the object. An owned document ID is the only record key needed to preview or download a registered original.

Invoke the Edge Function `vendor-verification-document` using JSON `{evidence_id: string, side: "vendor", download?: boolean}`. The Admin portal uses `side: "admin"`. The function verifies the session, asks the service-only locator to authorize the original, and returns `{signed_url: string, expires_in: 60, mime_type: string}`. Keep the bearer URL transient. A new authorized call refreshes an expired preview. An unknown, foreign or unavailable original returns a generic 404. Use the returned MIME to render supported images/PDF.

The server-only SQL signature is `vendor_verification_document_signing_location(evidence uuid, actor uuid, aal text, side text)` returning `bucket text, path text, mime_type text, filename text`. The Edge Function supplies identity and AAL after token verification. Admin signing requires AAL2, the Admin role and independence from the owning account. A Seller member can open their own eligible evidence while non-approved, subject to the Phase 4 ownership and prefix rules. Phase 7 support attachment signing is a separate existing contract.

## Affected clients and required replacements

The Phase 8B audit identifies the following active areas. The Windows dependency manifest was unavailable to this repository. Verify the actual route and query inventory in the Windows checkout before releasing the restrictive migration. [Seller audit](FACTORY1800_PHASE8_SELLER_AUDIT.md)

| Seller route or client area | Required change before cutover |
| --- | --- |
| `/orders`, `/orders/:id`, `/shipping` and order summaries | Replace wildcard reads and order/item/history/shipment embeds with `vendor_fulfilment_list`. Replace delivery contact, raw tracking URL, internal inspection details, package free text and full notes with the scoped work, item and pickup fields where relevant. Use explicit allowlisted header columns for filtered counts when needed. |
| `/returns` | Select only `id, vendor_id, vendor_order_item_id, status, reason, recommendation, created_at, updated_at`. Use the advisory command for responses. Replace wildcard joins, raw evidence paths, internal inspection notes and parent customer-return IDs. |
| `/invoices`, finance and order lookup | Keep the Phase 5 invoice RPCs and Phase 6 reconciliation. Use the Vendor work UUID for the legacy invoice and the projected number/date for display. Remove dependencies on raw invoice paths and the internal customer order ID. |
| `/onboarding`, `/documents`, `/category-requests` and any account setting route | Replace direct document/bank reads and writes with the Phase 4 and Phase 8C contracts. Remove browser calls to the old document-locator RPCs. Use minimal explicit `vendors` fields or the existing status RPC. Use `vendor_submit_onboarding` instead of directly setting status/completion. Address and agreement maintenance continue through their existing guards. |
| Account bootstrap and membership | Keep creation of the user's own draft and initial own `owner` membership. Read only the signed-in user's membership. Any staff assignment or membership mutation requires the trusted operation already used by the project. |
| Shared client adapters, dashboards and exports | Search direct `select('*')`, generated wildcard selects, count queries, embeds, status writes, storage signing and any Realtime subscriptions for all affected tables. Use explicit projections before the cutover. |

After 057, the selectable order/item/history/shipment columns are listed in the migration. Buyer name, phone, address and instructions, private invoice paths, internal parent/order-item identifiers and raw inspection fields are excluded. Order and shipment writes continue through authorized commands. Direct browser CRUD on bank and verification records is revoked. `vendors` remains a narrow self-scoped account surface. `vendor_users` retains only self-read and own first-owner bootstrap for browser users. Existing policies remain responsible for authorized address, agreement and initial category maintenance. [Cutover migration](supabase/migrations/202612180057_vendor_security_browser_cutover.sql)

## Acceptance and deployment

1. Compare the Windows dependency manifest and actual application calls with this contract. Reconcile the existing 048–055 schema/history discrepancy before updating a shared environment.
2. Apply **056 only** in shared staging. Provision the server-only Vault entry `vendor_bank_encryption_v1` using a randomly generated key of at least 32 characters. Keep the key backed up and restricted. Confirm any payment consumer can handle existing values and the new ciphertext format. Deploy and validate the new verification signer on the same environment.
3. Release compatible Admin and Seller clients and confirm there is no traffic to the legacy direct accesses. Check named identifiers, filters, pagination, onboarding, actual preview/download bytes and scope across old and new records. Signers and the Vault entry must be operational before the affected clients depend on them.
4. Apply **057 as a separate, coordinated cutover**. Verify anonymous, two approved tenants, pending/rejected/suspended members, a customer and independent Admin AAL1/AAL2. Exercise cross-vendor and direct column/write denials, safe reads and writes, signed evidence expiry, Vendor support, and Admin financial review. Protect any stale client by pausing the affected forms or routes during rollout. Keep browser grants restricted if a forward fix is needed.

The Admin repository did not modify or deploy the Windows application. [Implementation report](FACTORY1800_PHASE8C_SECURITY_IMPLEMENTATION_REPORT.md)

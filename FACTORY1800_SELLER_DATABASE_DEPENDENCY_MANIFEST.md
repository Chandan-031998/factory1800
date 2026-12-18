# Factory1800 Seller Central database dependency manifest

Scope: active routes from `src/App.tsx` and their invoked services, source inspected 18 December 2026. This is a source manifest, not a claim that RLS is correct. No records were accessed. Line numbers refer to the compact current files.

## Active direct browser table dependencies

| Source / active route | Table, operation and projection | Filters / identity | UI purpose and consumed fields | Sensitive exposure / minimal safe projection / replacement |
|---|---|---|---|---|
| `AuthContext.tsx:28`, all authenticated routes | `vendor_users` select `vendor_id,vendors(*)` | `user_id=auth.uid()` | membership and Vendor status/profile | `vendors(*)` is overbroad; project `id,status,store_name,business_name,logo_url`. Removing direct grant breaks auth/guard unless an identity RPC replaces it. |
| `cataloguePhase2.ts:6`, catalogue/finance services | `vendor_users` select `vendor_id` | `user_id=auth.uid()` | resolves scoped Vendor UUID | minimal already; no customer/bank fields. Could centralize in identity RPC. |
| `vendorOrders.ts:4`, `/orders` | `vendor_orders` select `id,order_number,status,payment_status,created_at,vendor_earnings,vendor_order_items(id,product_name,variant_description,quantity,unit_price,vendor_earnings,supply_price_paise,image_path,catalog_order_item_id,vendor_product_id)` | RLS only; ordered created_at | fulfilment list, historical supply/earnings | no customer identity requested. Safe projection should omit `unit_price` if retail price; preserve historical `supply_price_paise`, qty and product snapshot. No replacement RPC for reads. |
| `vendorOrders.ts:5`, `/orders/:id` | `vendor_orders` projection above plus `vendor_order_status_history(from_status,to_status,note,created_at)` and `vendor_shipments(status,awb_number,tracking_url,expected_delivery_at,pickup_scheduled_at,picked_up_at,package_details,inspection_result)` | `id=:route UUID`, RLS | order detail/status/shipment | `package_details` may contain sensitive delivery detail; reduce to operational package summary. RLS must enforce owning Vendor. Writes already use `catalog_vendor_status_change` and `catalog_vendor_order_message`. |
| `ShippingPage.tsx`, `/shipping` | `vendor_fulfilment_list` via `vendorOrders.ts` | authenticated Vendor RPC | pickup milestones and product summaries | Direct shipment/order join removed; uses only authorised fulfilment and pickup projections. |
| `vendorReturns.ts`, `/returns` | `vendor_return_cases` restricted case projection plus bounded `vendor_fulfilment_list` item matching | Vendor RLS and authenticated RPC | return response/detail and safe product/order labels | no nested return join; exact item IDs only. A dedicated return-label RPC remains preferable for unbounded historical lookup. |
| `vendorDashboard.ts:12`, dashboard | `vendor_shipments` select `id,status,pickup_scheduled_at,picked_up_at,inspection_result,created_at` | RLS | dashboard metrics | minimal operational summary. |
| `vendorDashboard.ts:13`, dashboard | `vendor_transactions` select `id,amount,occurred_at,transaction_type` | RLS | recorded-earnings summary | legacy `amount` is INR; no bank/account fields. Phase 6 `catalog_settlement_list` is the safer settlement summary replacement. |
| `vendorDashboard.ts`, live `/dashboard` | `vendor_dashboard_summary(target,start_day,end_day)` | authenticated approved Vendor membership | current queues, date-bounded activity, all-cycle settlement summary | replaces dashboard direct order/shipment/transaction aggregation; returns only documented counts and paise strings. |
| `vendorSettlements.ts:10`, legacy/transaction uses | `vendor_transactions` select `id,transaction_type,amount,currency,source_reference,occurred_at,vendor_order_id` | `catalog_settlement_id=:id` | legacy transaction detail | source reference/order ID is acceptable only under RLS; replace settlement detail with `catalog_settlement_statement` where possible. |
| `catalogAssignments.ts:5`, older assigned-product consumers | `catalog_vendor_assignments` select `id,product_id,supply_price_paise,proposed_price_paise,preparation_days,customization_available,confirmed_at,created_at` | `ended_at is null`, RLS | assignment cards | supply price is legitimate Vendor data; replacement already exists: `vendor_catalogue_assignments`/`vendor_catalogue_assignment`. |
| `vendorNotifications.ts:9–10`, `/notifications` | `vendor_notifications` select `*`; update `read_at` | RLS; IDs from rendered rows | inbox/read-state | `select(*)` is overbroad. Safe projection: `id,destination,read_at,created_at,title,message,category,type`; update only `read_at`. |
| `vendorSupport.ts:3`, support routes | `vendor_users` select `vendor_id` | `user_id=auth.uid()` | membership including non-approved accounts | minimal. All ticket data uses Phase 7 RPCs; no direct ticket/message reads/writes active. |
| `vendorOnboarding.ts:9–21`, `/onboarding`, `/settings` | `vendor_users`, `categories`, `vendors(*)`, `vendor_categories`, `vendor_addresses(*)`, `vendor_documents(*)`, `vendor_bank_accounts(*)`, `vendor_agreements`; inserts/updates/deletes/upserts across same | membership vendor ID; own rows | registration, profile, address, bank, documents | highest sensitive direct surface: `vendors(*)`, documents storage paths, encrypted/masked bank fields, bank account identifiers. Minimal reads: explicit onboarding fields; never return `encrypted_account_number` or raw private paths. Phase 4 has `vendor_onboarding_status`/`vendor_submit_onboarding` but does **not** replace every persistence operation. Direct grants removal breaks onboarding unless scoped persistence RPCs are supplied. |
| `vendor.ts:10–18`, legacy onboarding service (may be imported by older onboarding variants) | same onboarding tables; includes deletes/reinserts, bank upsert and `vendors.status` update | own vendor ID | legacy persistence | classify legacy/inactive unless imported by live `OnboardingPageFixed`; verify before grant removal. It directly writes `encrypted_account_number`, a P0 redesign target. |
| `EngagementPages.tsx`, active `/marketing`, `/reviews`, `/reports` | no database access | n/a | honest unavailable states and authorised-workspace links | legacy dynamic wildcard reads, promotion write and report counts removed; promotion/review/report APIs are pending Admin contracts. |

## Contract-backed RPC / Storage dependencies already replacing tables

| Service | RPC / authorized mechanism | Direct dependency it can replace |
|---|---|---|
| `cataloguePhase2.ts` | `vendor_submission_inventory`, `vendor_catalogue_assignments`, `vendor_catalogue_assignment`, `adjust_assigned_catalogue_stock` | dataset/assignment reads and stock writes |
| `categoryRequests.ts` | Phase 4 permission/list/detail/command/document/onboarding RPCs | category/document status and final onboarding submission |
| `commercialQuotations.ts` | Phase 3 commercial list/detail/command/product RPCs | quotation tables |
| `supplierInvoices.ts` | Phase 5 invoice list/detail/candidates/command/register/original | invoice tables and private originals |
| `vendorSettlements.ts` | `catalog_settlement_list`, `catalog_settlement_statement`, `catalog_settlement_command` | settlement list/detail/question and payment projections |
| `vendorSupport.ts` | Phase 7 config/list/detail/command/read plus signer | ticket/message/attachment/read-state tables |
| `vendorOrders.ts` | `catalog_vendor_status_change`, `catalog_vendor_order_message` | order status/issue writes only; no scoped read RPC |
| `vendorReturns.ts` | `catalog_vendor_return_response` | return response write only |

## Inactive/legacy code to exclude from live-grant decisions

`src/pages/final/EngagementPages.tsx.bak`, `VendorInvoicesPage.tsx` (not routed), older onboarding/page variants and services not imported by `App.tsx` are not proof of active functionality. Preserve source until deliberate cleanup, but do not retain broad grants solely for them.

## Sensitive-data conclusions for Phase 8C-1B

- No active order service requests customer name, phone, address or delivery instructions by name; verify nested relations/RLS do not add them.
- Bank reads use `vendor_bank_accounts(*)`; this can expose encrypted/masked fields and must be replaced by an explicit own-bank projection before grants are narrowed.
- **Updated:** the active `vendorOnboarding.ts` bank path now uses `vendor_bank_accounts_status` and `vendor_save_bank_account`; it has no direct `vendor_bank_accounts` read/write fallback. The historical manifest entry remains as pre-replacement evidence.
- **Updated:** the active final onboarding action uses `vendor_onboarding_status` and `vendor_submit_onboarding`; it no longer writes `vendors.status`, onboarding completion or approval fields from the browser.
- **Updated:** active onboarding verification reads and registration now use `vendor_documents_status`, `vendor_verification_storage` and `vendor_register_document`; preview/download use the `vendor-verification-document` Edge Function. The old locator RPC and browser-side signed URL construction were removed from routed document views.
- Document reads use `vendor_documents(*)` and storage paths in onboarding; use document IDs/status/expiry and signer/location RPCs instead.
- There is no browser service-role credential in these sources.

## C6E cutover-audit limitation

`202612180057_vendor_security_browser_cutover.sql` is not present in this repository. The active direct notification, onboarding, settlement-transaction and assignment dependencies therefore remain **requires exact migration comparison**, not approved retained grants. Historical `src/services/vendor.ts` direct bank/document/status access is inactive legacy code and must remain unrouted.

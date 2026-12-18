# Factory1800 Phase 8C-C6F Seller cutover contract

Use this contract with the [dependency matrix](FACTORY1800_PHASE8C_C6F_DEPENDENCY_MATRIX.md). The [canonical 057 SQL](supabase/migrations/202612180057_vendor_security_browser_cutover.sql) lives in the Admin repo. The [byte-identical Windows reference](handover/phase8c-c6f/202612180057_vendor_security_browser_cutover.reference.sql) is for comparison and must stay outside any migration runner.

## Vendor inbox

The Seller table is `public.vendor_notifications`. The inspected baseline has exactly these fields.

| Field | PostgreSQL type | Access |
| --- | --- | --- |
| `id, vendor_id` | `uuid`, required | Read own Vendor rows |
| `title, body` | `text`, required | Read. Render plain text. |
| `created_at` | `timestamptz`, required | Read |
| `destination` | Nullable `text` | Read |
| `read_at` | Nullable `timestamptz` | Read and update |

Use `select('id,vendor_id,title,body,created_at,destination,read_at')` with `eq('vendor_id', vendorId)` and order by `created_at DESC,id DESC`. The table-level SELECT survives 057. Replace `*` in the client to fix its field dependencies. `body` is the text field. `message`, `category` and `type` are absent from this projection and the inspected table.

The inherited permissive SELECT policies and UPDATE policy require `is_vendor_member(vendor_id)` from the real session. The UPDATE policy checks the row before and after. There is no approved-only filter for this inbox, so existing members can read and mark notices while pending, under review, rejected or suspended. 040 revokes broad UPDATE and grants authenticated `UPDATE(read_at)` only. Inherited table INSERT/DELETE privileges do not have permitting browser RLS policies. No content, destination, identity or creation-date mutations are supported.

- Mark one with `update({ read_at: timestamp }).eq('vendor_id', vendorId).eq('id', noticeId)`. Add `is('read_at', null)` for first-read semantics. To mark unread, set null on the scoped ID.
- Mark all unread with one `update({ read_at: timestamp }).eq('vendor_id', vendorId).is('read_at', null)`. This is scoped to the tenant, independent of the current UI page. RLS filters a foreign tenant to zero affected rows. Revalidate the unread count after completion.
- `mark_notification_read(notification_id uuid) returns void` is the separate per-user `public.notifications` RPC. Phase 7 `vendor_support_mark_read(target uuid, side text, seen_revision integer) returns void` updates a ticket receipt. The Seller inbox continues to use its direct read-state column.
- `destination` is a nullable relative route. Support current producer paths `/onboarding`, `/documents?document=<uuid>`, `/category-requests/<uuid>`, `/products/<uuid>`, `/assigned-products/<uuid>`, `/orders/<uuid>`, `/returns`, `/commercial-quotations/<uuid>`, `/invoices/<uuid>`, `/settlements`, `/settlements/<uuid>`, and `/support/<uuid>` where routed in Windows. Fall back to the inbox for absent or unknown paths and reauthorize the record at the destination. Studio's per-user inbox is separate.

Sources: [040 notification column and grants](supabase/migrations/202612160040_catalog_vendor_fulfilment.sql#L21), [personal inbox RPC](supabase/migrations/202612060015_fulfilment_returns.sql#L40), [Phase 7 receipts](supabase/migrations/202612180055_vendor_support_workspace.sql#L360).

## Account identity, registration and onboarding

### `vendors` and `vendor_users`

Replace AuthContext's `vendor_id,vendors(*)` projection with this session-scoped read. If a caller only needs the tenant ID, select `vendor_id` alone.

```ts
const membership = await supabase
  .from('vendor_users')
  .select('vendor_id,role,vendors(id,status,store_name,business_name,logo_url)')
  .eq('user_id', user.id)
  .maybeSingle()
```

The authenticated table SELECT on `vendor_users` includes `vendor_id uuid`, `user_id uuid`, `role text` (`owner | member`) and `created_at timestamptz`. RLS allows self-read only. Initial INSERT grants cover exactly `vendor_id,user_id,role`. Insert the real current user as `owner` only for their own draft with no membership. `vendor_can_bootstrap_owner(target uuid) returns boolean` is the authenticated policy helper, not a mutation endpoint. It checks Auth identity, account creator, draft status and absence of membership. Browser UPDATE and DELETE are revoked. If registration partially succeeds, recover the existing own draft by the creator filter before retrying the membership insert. A creator-before-membership can read their own narrow draft. Approval-based operational APIs begin only with actual approved membership.

| `vendors` fields | Types | 057 browser ACL |
| --- | --- | --- |
| `id, created_by_user_id` | `uuid`; creator has the Auth ID default | SELECT, INSERT |
| `business_name, store_name` | Required `text` | SELECT, INSERT, UPDATE |
| `business_description, business_type, website_url, business_email, business_phone, logo_url, banner_url` | Nullable `text` | SELECT, INSERT, UPDATE |
| `year_established` | Nullable `integer` | SELECT, INSERT, UPDATE |
| `onboarding_step` | `smallint`, 1–7 | SELECT, INSERT, UPDATE |
| `status` | `text`: `draft,pending_verification,under_review,approved,rejected,suspended` | SELECT, INSERT as `draft` only |
| `onboarding_completed` | `boolean` | SELECT only. Draft creation uses the default. |
| `approved_at,created_at,updated_at` | `timestamptz`; only `approved_at` nullable | SELECT only |

Record access restricts SELECT to the creator or a member. Use an explicit profile query filtered by `id = vendorId`. For an onboarding form, select `id,business_name,store_name,business_description,business_type,year_established,website_url,business_email,business_phone,logo_url,banner_url,status,onboarding_step,onboarding_completed,approved_at,updated_at`. Create with the editable business fields and optional `id`, or explicitly use `status:'draft'` and own `created_by_user_id`. An INSERT with returning must request only selectable fields. The browser has no DELETE or wildcard SELECT. Timestamps, review identities, remarks, approval and completion must never be part of a client write payload.

| State | Effective profile maintenance and other boundaries |
| --- | --- |
| Draft / pending verification | Owned editable profile fields can be updated subject to the inherited creator/member policies. Both support evidence/address maintenance when applicable. Only the creator can submit a complete draft. Pending accounts cannot resubmit until a workflow transition allows it. |
| Rejected | 057 alone blocks an unchanged rejected row through the inherited permissive checks. With 059, eligible owning members can update the existing profile allowlist while the row remains rejected. The status RPC reports `can_edit` for members only in this state. The creator resubmits through the existing readiness and version checks. Follow the [C6F.1 onboarding contract](FACTORY1800_PHASE8C_C6F1_SELLER_ONBOARDING_CONTRACT.md). |
| Under review / suspended | Own status, membership, eligible evidence reads, inbox and support remain available. Core profile and onboarding evidence writes are locked. Protected operational data remains gated. |
| Approved | Own profile is readable. Direct core profile updates are barred by 057 RLS. Existing address, agreement and approved-owner bank/evidence operations have their own rules below. Studio capabilities are a separate record. If Seller settings require approved Vendor core business-field edits, that requires an approved change workflow. |

`vendor_onboarding_status(target uuid) returns jsonb` is a scoped creator/member read. It returns `id uuid`, `status,store_name,business_name,remarks text`, `onboarding_step` integer, `completed,can_edit,can_upload,can_submit,bank_on_file boolean`, `updated_at,submitted_at,reviewed_at timestamptz`, `submission_blockers,review_blockers text[]`, and `history[]` (up to 100 of `{id bigint,created_at timestamptz,action text,from_status text|null,status text|null,note text|null}`). `remarks`, `submitted_at`, and `reviewed_at` can be null.

`vendor_submit_onboarding(target uuid, expected_updated_at timestamptz, request_id uuid) returns jsonb` returns `{id uuid,status:'pending_verification',updated_at timestamptz}`. A complete draft/rejected application is required. The owner supplies the latest timestamp, gets `40001` on stale changes and `23514` on failed checks, and reuses the request UUID only for an exact retry. Admin review uses `admin_review_vendor(target uuid, operation text, note text, attest boolean default false) returns void`, requires independent Admin AAL2 scope, and applies review transitions including verification and approval. Its `corrections` action is available only from pending/under-review, so it cannot reopen an already rejected profile.

Sources: [057 account and membership ACL](supabase/migrations/202612180057_vendor_security_browser_cutover.sql#L47), [023 guard](supabase/migrations/202612110023_vendor_admin_verification.sql#L58), [052 account RPCs](supabase/migrations/202612180052_vendor_category_expansion.sql#L619).

### Addresses, category links, agreements

These relations retain the inherited authenticated CRUD grants as observed. A table grant alone is insufficient. RLS requires owning membership and evidence triggers narrow writable state and fields. Prefer explicit scoped reads, an ID plus tenant filter for record changes, and inserts with the trusted tenant ID derived from AuthContext. A caller-supplied Vendor UUID never authorizes a row.

| Relation | Exact baseline fields and safe Seller operations |
| --- | --- |
| `vendor_addresses` | Own read `id,vendor_id,address_type,address_line1,address_line2,city,state,country,postal_code,landmark,contact_name,contact_number,created_at`. IDs are UUID, creation is timestamptz, other fields are text. `address_type` is `registered,pickup,return`; line 2, state, landmark and contact fields are nullable. Insert with generated ID and update only address/contact fields. Existing owned INSERT/UPDATE/DELETE policy and 023 guard allow changes in draft, pending, rejected and approved; under-review and suspended writes are blocked. The trigger prohibits moving a row to a different Vendor. Use the actual address UUID for updates instead of assuming address type is a unique upsert key. |
| `vendor_categories` | Keys `vendor_id,category_id uuid`. Review columns are `approved_at,corrections_requested_at timestamptz`, `approved_by,corrections_requested_by uuid`, `review_note text`, all nullable. Use `vendor_category_permissions` for Seller decisions and display. Initial unapproved registrations can insert only their own `vendor_id,category_id` pairs, and remove unapproved selections when editable. Approved links are immutable to the Seller. 028 guards review fields and identity changes under correction. 052 requires category-request RPCs for new or changed links of approved, suspended or previously approved accounts. Under-review/suspended evidence writes are blocked. |
| `vendor_agreements` | Own read `id,vendor_id,agreement_identifier,agreement_version,accepted_at,accepted_by,acceptance_status`. IDs and signer are UUID, accepted time is timestamptz, versions/identifier/state are text. Append an accepted version with `vendor_id,agreement_identifier,agreement_version,accepted_by`; `accepted_by` must equal the session user, `acceptance_status` defaults to `accepted`, and the trigger sets `accepted_at`. Do not persist a client-supplied revocation. Direct UPDATE/DELETE is blocked by the 023 trigger even where the ACL exists. A change in terms needs a new acceptance row. |

`vendor_category_permissions(target uuid) returns jsonb` returns an array with `{id uuid,name text,parent_id uuid|null,parent_name text|null,approved_at timestamptz|null,can_submit_products boolean,can_request boolean,request_id uuid|null,request_state text|null,document_rules:{document_type text,expiry_required boolean}[]}` for visible categories. Creator/member scope applies. Operational eligibility booleans only become true for approved members as allowed by the category rules. Use the existing active category picker before initial selection. For post-approval changes use `vendor_category_request_command(target uuid,supplier uuid,category uuid,side text,action text,expected_revision integer,request_id uuid,body jsonb default '{}') returns jsonb` with `side:'vendor'`; command results carry `id,reference,state,revision,version`. Follow the [Phase 4 request actions and response contract](FACTORY1800_PHASE4_VENDOR_CONTRACT.md) for exact transition inputs. No direct approval mutation is supported. [023 evidence guards](supabase/migrations/202612110023_vendor_admin_verification.sql#L111) · [028 category enforcement](supabase/migrations/202612110028_vendor_category_verification.sql#L175) · [052 expansion guard](supabase/migrations/202612180052_vendor_category_expansion.sql#L143)

### Banking and verification

057 revokes all browser table privileges and column grants on `vendor_bank_accounts` and `vendor_documents`, and browser execute on both standalone document location functions. Thus the supported contract remains [056 banking, evidence and fulfilment](FACTORY1800_PHASE8C_SECURITY_VENDOR_CONTRACT.md).

- `vendor_bank_accounts_status(target uuid)` and `vendor_save_bank_account(target uuid,account_id uuid,expected_revision uuid,holder_name text,new_bank_name text,account_number text,ifsc_code text default null,branch text default null)` return only `id uuid, bank_name text, masked_account_number text, status text, account_on_file boolean, created_at timestamptz, revision uuid`. The number is write-only and encrypted using the server Vault prerequisite. Owners enter it again on replacement. The owner must be the creator and hold the owning membership. Writes reject under-review and suspended accounts.
- `vendor_documents_status(target uuid)`, `vendor_verification_storage(target uuid)` and `vendor_register_document(target uuid,document_type text,storage_path text,request_id uuid,category_request uuid default null,replaces uuid default null)` each return JSON. Status returns scoped metadata/IDs, storage returns controlled upload settings, and register returns `{id uuid,status:'pending'}`. An uploader passes only their own newly uploaded object key for registration. Preview/download uses `vendor-verification-document` with `{evidence_id,side:'vendor',download?}` and receives `{signed_url,expires_in:60,mime_type}`. Do not use Storage SELECT for registered evidence or browser-read a raw private path. Under-review and suspended eligible members retain authorized evidence previews while uploads remain blocked. Support attachment and legacy catalogue invoice access retain their separately scoped signers. [Phase 4](FACTORY1800_PHASE4_VENDOR_CONTRACT.md) · [057 Storage cutover](supabase/migrations/202612180057_vendor_security_browser_cutover.sql#L93)

## Settlements and transaction history

057 leaves `vendor_transactions` alone. Its inherited table SELECT survives; 047 revokes browser writes and constrains the baseline member SELECT to approved operational ownership for a Seller. A client filter complements this ownership check. The inspected SQL schema is:

```text
id uuid, vendor_id uuid, vendor_order_id uuid|null, transaction_type text,
amount numeric(14,2), currency char(3), source_reference text,
occurred_at timestamptz, created_at timestamptz,
catalog_settlement_id uuid|null, catalog_earning_snapshot jsonb|null
```

The pre-cutover pane's directly selected columns remain selectable. For catalogue statements replace that query with `catalog_settlement_statement`; preserve the link by settlement ID. If a confirmed legacy non-catalogue transaction read must remain, use the minimum projection `id,transaction_type,amount,currency,occurred_at,vendor_order_id` and both `vendor_id=vendorId` and `catalog_settlement_id=settlementId`. Omit raw `catalog_earning_snapshot`; omit `source_reference` unless an existing authorized screen has a concrete need for its opaque reference. Do not expand to `orders`, customer contacts, private attachments, Admin notes, commissions-as-payable logic or a new write path. Read legacy `amount` in **major currency units**, INR rupees where `currency='INR'`, as a signed ledger amount. It is not a payment confirmation. Use bounded pages ordered `occurred_at DESC,id DESC` if direct legacy access is retained. Preserve currency, sign and decimal precision.

| Existing RPC | Exact arguments and response |
| --- | --- |
| `catalog_settlement_list` | `(side text,supplier uuid default null,from_day date default null,through_day date default null,state text default null,order_search text default '',settlement_search text default '',page_number integer default 1) returns jsonb`. Seller uses `side:'vendor'` and its approved Vendor UUID. `{count,rows,summary}`; 25 statement rows per page, sorted `cycle_end DESC,id ASC`. `rows[]` has `id,vendor_id` UUIDs, `vendor_name,status,payment_reference` text, `cycle_start,cycle_end` dates and `payable_paise,confirmed_paise` decimal strings. Confirmed and reference can be null. Summary returns `eligible_paise,awaiting_paise,processing_paise,confirmed_paise,outstanding_paise,disputed_paise,deductions_paise` decimal strings plus `historical_confirmations` integer. Date filters overlap statement cycles. |
| `catalog_settlement_statement` | `(target uuid,side text) returns jsonb`. The server resolves the settlement and checks approved ownership and a linked catalogue earning; foreign and unavailable rows raise `42501`. Returns one complete statement. There is no SQL page parameter for its `lines` or `history`; page those locally if needed. |
| `catalog_settlement_command` | `(target uuid,supplier uuid,side text,operation text,expected_revision integer,request_id uuid,body jsonb default '{}') returns jsonb`. Seller may send only `operation:'question'` when offered, body `{reason:text}`, own supplier, current integer revision and new UUID per new action. Returns `{id uuid,revision integer,status text}`. Use the same UUID for an exact retry. No Seller payment/adjustment/resolve/proof command. |

The statement includes list identity, status, cycle, payable, confirmed and reference fields plus:

- `reference uuid,revision integer,currency:'INR',gross_paise,deductions_paise,remaining_paise` (paise strings; remaining can be null), `bank_confirmed_at timestamptz|null,payment_date date|null,payment_method text|null,question_open boolean,allowed_actions text[]`.
- `company {business_name,business_address,support_email}` strings or empty object, `vendor_contact text|null`, `lines[]`, `invoices[]` and `history[]`.
- `lines[]` has `id uuid,type text,amount_paise string,order_id uuid|null,order_reference text|null,customer_order_reference text|null,items[],snapshot boolean,date timestamptz,reason text|null`. Snapshot items carry `item_id uuid,name text,variant text|null,quantity integer,unit_paise integer`. The customer order reference is a display reference, with no contact details. Legacy snapshots can produce an empty `items` array.
- `invoices[]` has `id uuid,reference text,version integer,supplier_number text,total_paise bigint,covered_agreed_paise bigint,matching_line_paise bigint,covered_lines bigint,invoice_lines bigint`. These are reconciliation claims, separate from earnings/payment. Use only their authorized display context.
- `history[]` has `id bigint,action text,date timestamptz,status text|null,invoice jsonb|null,reason text|null,actor uuid|null,proof_available boolean`. Seller gets null actor, false proof flag and only shared dispute/adjustment reasons where applicable. The statement exposes no raw bank record or Admin proof location. Unknown historical confirmations remain null.

Sources: [047 operational RLS](supabase/migrations/202612170047_vendor_operational_authorization.sql), [054 statement](supabase/migrations/202612180054_catalog_settlement_reconciliation.sql#L347), [054 list](supabase/migrations/202612180054_catalog_settlement_reconciliation.sql#L415), [Phase 6 exact contract](FACTORY1800_PHASE6_VENDOR_CONTRACT.md).

## Assignments and inventory

039 explicitly grants authenticated SELECT on `catalog_vendor_assignments`. Its 047 policy allows AAL2 Admin or approved owning Vendor. 057 leaves both in place. Seller browser writes are absent. The inspected fields are `id,product_id,vendor_id,assigned_by uuid` (only `assigned_by` nullable), `supply_price_paise,proposed_price_paise,preparation_days integer` (proposal nullable), `customization_available boolean`, `confirmed_at,created_at,ended_at timestamptz` (confirmation and end nullable), and `vendor_notes,end_reason text|null`. For a retained active-only list, use the known Vendor UUID and `ended_at IS NULL`, the explicit older projection in the manifest, and bounded pages ordered by `created_at DESC,id ASC`. Prefer the RPC when its history semantics fit. The dedicated RPC omits `proposed_price_paise`. If the UI displays a live proposal, keep a narrow SELECT of `id,proposed_price_paise` scoped by own Vendor, assigned IDs and active state. `assigned_by` stays out of the Seller UI.

| RPC | Exact arguments and behavior |
| --- | --- |
| `vendor_catalogue_assignments` | `(supplier uuid,page_number integer default 1) returns jsonb`. `{count,rows}`, 25 per page, page 1–100000, `created_at DESC,id ASC`. Full count and pages include active and ended assignments. A client filter of the current returned page cannot produce an exact all-pages active count. |
| `vendor_catalogue_assignment` | `(assignment uuid) returns jsonb`. One scoped projection by assignment UUID; approved member required even for owned history. Foreign or missing ID is denied. |
| `vendor_submission_inventory` | `(supplier uuid,page_number integer default 1,search text default '') returns jsonb`. `{count,rows}` for owned dataset inventory, 25 per page ordered by `updated_at DESC NULLS LAST,id`. Search takes up to 120 characters against name/SKU; page 1–100000. |
| `adjust_assigned_catalogue_stock` | `(assignment uuid,variant uuid,delta integer,expected_available integer,reason text,request_id uuid) returns jsonb`. Approved owner member, active confirmed eligible assignment, active variant of that product, reason 3–2,000 characters and exact expected available units. Signed nonzero delta. Expected and resulting availability are 0–10,000,000 units. Returns `{assignment_id uuid,variant_id uuid,previous_available integer,available integer,movement_id uuid}`. Stale availability returns `40001`. Exact request replay returns the prior result; changed payload with same request key returns `22023`. Server preserves reservations. |
| `confirm_catalog_assignment` | `(assignment uuid,quantities jsonb) returns void`. Array of exact active variant IDs as `[{variant_id:uuid,available:integer}]`. Applicable to active, eligible owned assignments. Prefer the adjustment RPC for subsequent individual variant writes with reason, revision and retry protection. |
| `propose_catalog_supply_price` | `(assignment uuid,price_paise integer) returns void`. Approved eligible owning member proposes positive integer paise on an active assignment. The proposal does not itself change agreed prices or storefront retail prices. |

Assignment projection keys are `assignment_id,product_id uuid`; `product_name,category,image_path,notes,end_reason text` with nullable optional values except the name; `supply_price_paise,preparation_days integer`; `customization_available,can_confirm,can_update_availability boolean`; `created_at,confirmed_at,ended_at timestamptz` with nullable confirmation/end; `state` of `awaiting_confirmation,confirmed,ended`; `originating_submission {id uuid,event_id string}|null`; `variants[] {id uuid,sku text,title text|null,retail_price_paise integer,available integer}`. Ended records return an empty variant array. The image is curated storefront media. Retail values are read-only context.

The submission inventory projection is distinct: `rows[]` has `id uuid,name,sku,category_name,subcategory_name text`, `vendor_price numeric` in legacy major currency units, `available_quantity integer,approval_status text,updated_at,submitted_at timestamptz`, `corrections_requested boolean`, `thumbnail_id uuid|null`, `media {linked_count,image_count,available_images,available_count,state}`, `variants[] {id uuid,sku text,options jsonb,available integer,active boolean}`, and `catalogue_links[] {product_id uuid,name text,assignment_id uuid|null,assignment_state text|null}`. Category names, vendor price and submission time can be null. Dataset stock is evidence separate from sellable catalogue availability. Optional authorized thumbnails use `vendor_dataset_thumbnail_locations(supplier uuid,media_ids uuid[]) returns jsonb` for at most 100 owned IDs, applies the private product-media policy, and returns `[{id uuid,bucket text,path text}]` for scoped thumbnail signing. It cannot resolve registered verification evidence.

Sources: [039 SELECT grant](supabase/migrations/202612160039_catalog_vendor_assignments.sql#L21), [047 assignment ownership](supabase/migrations/202612170047_vendor_operational_authorization.sql#L15), [050 assignments and inventory](supabase/migrations/202612170050_catalogue_source_and_supplier.sql#L285).

## Final cutover sequence

1. Compare the Windows direct calls and branch with the [dependency matrix](FACTORY1800_PHASE8C_C6F_DEPENDENCY_MATRIX.md). Keep obsolete direct bank, document, order, shipment, profile status and finance write code unrouted. Reconcile 048–055 in separately authorized staging work.
2. Stage 056 and the limited Vault secret and signers. Stage 058 for `vendor_dashboard_summary(target uuid,start_day date,end_day date) returns jsonb`, which serves approved scoped counts and exact Phase 6 amounts without direct shipment/ledger calls. Its dated counts use IST calendar dates. [Dashboard contract](FACTORY1800_PHASE8C_DASHBOARD_VENDOR_CONTRACT.md)
3. Confirm the inherited grants and complete policy predicates in canonical staging. After both clients use the appropriate projections, coordinate 057 separately, then apply 059 before enabling rejected profile corrections. Run two-tenant and persona tests for membership, onetime bootstrap, read-all, status freezes, rejected core corrections, account resubmission, scoped settlement history, assignment proposal and availability, returns labels and all signers. Check for remaining wildcard/error responses before release.
4. Keep promotions, reviews and expanded reporting in their deferred scope. Factory1800 retains control of retail price, marketing, publication and customer-facing fulfilment.

# Factory1800 Phase 8C-3A Seller account and settings contract

Use the authenticated Seller session and resolve the account from the user's own membership. The server enforces the authorizations below. A Vendor UUID in a request identifies a record.

## Account and store profile

Use `vendor_users.select('vendor_id,role,vendors(id,status,store_name,business_name,logo_url)').eq('user_id', user.id).maybeSingle()` for the current membership. Use this explicit larger profile projection for the account form.

```text
id,business_name,store_name,business_description,business_type,year_established,website_url,business_email,business_phone,logo_url,banner_url,status,onboarding_step,onboarding_completed,approved_at,updated_at
```

| Profile field | Type and validation | Seller write |
| --- | --- | --- |
| `business_name, store_name` | Non-null text. Trimmed nonempty values required for submission. | Editable onboarding states only |
| `business_description, business_type` | Nullable text. Business type must be nonempty for submission. | Same |
| `year_established` | Nullable integer, 1800–2100 when set. | Same |
| `website_url` | Nullable text. No new server URL validator. Render safe text or a validated link. | Same |
| `business_email` | Nullable text at rest. A valid email shape is required for submission. | Same |
| `business_phone` | Nullable text at rest. At least seven digits after normalization are required for submission. | Same |
| `logo_url, banner_url` | Nullable text references. The Admin preview renders only same-project public Storage object URLs. This contract does not grant Storage upload or publication access. | Same |
| `onboarding_step` | Smallint, 1–7. | Same |
| `status, onboarding_completed, approved_at, updated_at` | Text state, boolean, nullable timestamptz, timestamptz. Use status and revision from the server. | Read only. `status:'draft'` is permitted only at creation. |
| Review status and reasons | `vendor_onboarding_status(target uuid) returns jsonb`. Server owns approval, review, timestamps, decisions and reviewer attribution. | Read through the existing status/history response. |

For a draft or pending verification account, retain the existing creator or member profile-edit checks. For rejected accounts, 059 allows an actual owning Vendor member to update only the existing 057 allowlist while the row stays rejected. Under-review, suspended and approved core fields are read-only. Use `can_edit` from the status RPC, the explicit projection, and an update scoped to the Vendor UUID, current state and last `updated_at`. Handle an invisible/stale row or `42501` by refetching. Keep bank inputs and evidence records out of the profile patch.

`vendor_onboarding_status(target uuid)` returns `{id,status,store_name,business_name,onboarding_step,completed,updated_at,submitted_at,reviewed_at,remarks,submission_blockers,review_blockers,can_edit,can_upload,can_submit,bank_on_file,history}`. Review history contains event ID, timestamp, action, previous/current status and note. After profile or evidence correction, refetch the status. Only the account creator can submit an eligible complete draft/rejected application via `vendor_submit_onboarding(target uuid,expected_updated_at timestamptz,request_id uuid) returns jsonb`. It returns `{id,status:"pending_verification",updated_at}`, uses `40001` for stale revisions and `23514` for incomplete readiness, and stores an exact replay by request UUID. Do not include a state change in the profile PATCH. [C6F.1 correction flow](FACTORY1800_PHASE8C_C6F1_SELLER_ONBOARDING_CONTRACT.md)

## Addresses

`vendor_addresses` fields are `id uuid,vendor_id uuid,address_type text,address_line1 text,address_line2 text|null,city text,state text|null,country text,postal_code text,landmark text|null,contact_name text|null,contact_number text|null,created_at timestamptz`. `address_type` is `registered`, `pickup`, or `return`. Onboarding requires a complete line 1, city, country and postal code for each type. Contact name and number are optional, and the database does not impose a new telephone format on the address number.

- Select that projection and filter by own Vendor ID. Member RLS applies even while under review or suspended on reads. A draft creator must finish membership bootstrap before using direct address operations.
- Insert the Vendor UUID and editable address/contact fields. Edit or delete with both `id = addressId` and `vendor_id = vendorId`; use a returned identifier to confirm a change. Own members can write in draft, pending, rejected and approved states. The evidence guard rejects under-review and suspended writes and moving a row to a different Vendor.
- Address type is a classification, so use the actual address UUID for an update or delete. Keep the designated operational pickup record clear. The existing Admin fulfilment lookup takes a pickup record for booked work, and the Vendor detail lists all registered, pickup and return records.

```ts
const result = await supabase.from('vendor_addresses')
  .update({ contact_name: 'Warehouse contact', contact_number: '0123456789' })
  .eq('id', addressId)
  .eq('vendor_id', vendorId)
  .select('id,contact_name,contact_number')
  .maybeSingle()
```

[023 evidence write guard](supabase/migrations/202612110023_vendor_admin_verification.sql#L111) · [040 pickup projection](supabase/migrations/202612160040_catalog_vendor_fulfilment.sql#L441)

## Banking

Both existing RPCs return table rows with `id uuid,bank_name text,masked_account_number text|null,status text,account_on_file boolean,created_at timestamptz,revision uuid`. Status is the stored `pending`, `verified`, or `rejected` value. A null mask means the account ending is unavailable. At most the last four digits are returned.

| RPC | Ownership and inputs |
| --- | --- |
| `vendor_bank_accounts_status(target uuid)` | Authorized creator or member of the target. Read stored bank name, mask, state and revision. |
| `vendor_save_bank_account(target uuid,account_id uuid,expected_revision uuid,holder_name text,new_bank_name text,account_number text,ifsc_code text default null,branch text default null)` | The signed-in user must be both the account creator and a current `owner` member. Allowed in draft, pending verification, rejected and approved states. Initial insert sends null ID/revision; replacement sends both. Holder and bank names must be 1–120 trimmed characters, account number 6–18 digits, optional IFSC matches `^[A-Z]{4}0[A-Z0-9]{6}$` after uppercase/trim, and branch maxes out at 120 characters. |

A save returns a fresh revision, an account-on-file flag and pending verification. `22023` signals invalid input, `40001` stale/wrong account or revision (or competing initial insert), `42501` invalid actor/state and `55000` unavailable secure Vault configuration. Send the number only in the write request, then discard it. Keep request contents out of client logs, telemetry and persistent form storage. Browser access to the bank table remains denied.

Replacement archives any former bank verification reference, clears the active reference, sets the bank row to pending and records a sanitized event. Existing Admin approval uses bank-completeness checks, document review and the explicit account approval attestation. There is no separate Admin command that flips an individual bank row to verified in this codebase. A bank row's pending status does not change Vendor approval, initiate funds movement or alter current settlement eligibility. The Phase 6 contract does not gate settlement calculations on bank verification status. Treat any added hold or reapproval policy as a separate decision. [056 bank contract](supabase/migrations/202612180056_vendor_security_projections.sql#L112) · [Onboarding checks](supabase/migrations/202612110028_vendor_category_verification.sql#L60) · [Phase 6 settlement eligibility](FACTORY1800_PHASE6_VENDOR_CONTRACT.md)

## Documents and category verification

| Existing endpoint | Exact interface |
| --- | --- |
| Status/history | `vendor_documents_status(target uuid) returns jsonb`. Array entries include `id uuid,document_type text,status text,filename text,mime_type text|null,size_bytes text|null,created_at timestamptz,reviewed_at timestamptz|null,review_note text|null,expires_on date|null,category_request_id uuid|null,replaces_document_id uuid|null,replaced_by uuid|null,preview_available boolean,expiry_required boolean`. Status values are pending, verified or rejected. A verified document can become expired based on the stored date. The Seller view omits reviewer identity and raw path. |
| Upload configuration | `vendor_verification_storage(target uuid) returns jsonb`, fields `bucket text|null,prefix text,max_bytes bigint|null,mime_types text[],can_upload boolean`. Use the resolved private bucket, scoped prefix and supported types. |
| Register/replace | `vendor_register_document(target uuid,document_type text,storage_path text,request_id uuid,category_request uuid default null,replaces uuid default null) returns jsonb` with `{id uuid,status:"pending"}`. Upload a new unique key, then pass that key and matching prior reviewed evidence UUID. The type and request scope must match the prior row. Reuse the original request UUID only on exact retry. The previous record remains linked. |
| Signed preview/download | Edge `vendor-verification-document` with `{evidence_id uuid,side:"vendor",download?:boolean}`. Returns `{signed_url,expires_in:60,mime_type}`. Keep the URL transient. Use the same mechanism with `side:"admin"` in Admin. Ownership, document availability and signer AAL are checked by the service. |
| Category permissions and requests | `vendor_category_permissions(target uuid) returns jsonb` includes category IDs, approval and effective eligibility flags, open request state and document rules. Use the existing [Phase 4 category request commands](FACTORY1800_PHASE4_VENDOR_CONTRACT.md) to request an expansion. A direct write cannot approve a category. |

A scoped creator/member can read metadata. The actual upload policy requires owning membership, permitted file prefix/type/size and an eligible account state (draft, pending, rejected or approved). An approved Vendor can attach evidence to an eligible scoped category request. Under-review and suspended members can retain eligible previews of owned evidence while writes are locked. Review notes and prior/new evidence IDs drive the replacement workflow. Admin verifies, rejects or requests replacement using `admin_review_vendor_evidence_dated(target uuid,evidence uuid,operation text,note text,valid_until date default null) returns void`, subject to independent AAL2 and the existing review rules. Use the rejection/replacement reason and applicable expiry date. 059 continues to support rejected correction and resubmission. [052 verification metadata](supabase/migrations/202612180052_vendor_category_expansion.sql#L488) · [056 signer locator](supabase/migrations/202612180056_vendor_security_projections.sql#L214)

## Membership and preferences

The browser membership projection is `vendor_id uuid,user_id uuid,role text,created_at timestamptz`. A member reads only its own row. Initial INSERT of `vendor_id,user_id,role:'owner'` is restricted to the current creator of their own draft when no existing membership exists. Existing ownership and uniqueness rules apply. Browser UPDATE and DELETE are revoked. No dedicated trusted invitation, acceptance, staff removal, role change or ownership-transfer API exists in the reviewed application. The Admin membership tab reads a restricted roster for independent Admins. It has no mutation controls.

The inherited `vendor_notification_preferences` relation stores one row keyed by `vendor_id uuid`, with `in_app_enabled,email_enabled,low_stock_enabled,order_enabled,settlement_enabled boolean` (defaults true) and `updated_at timestamptz`. The observed inherited policy scopes access by membership. These fields are persisted metadata. The reviewed in-app inbox and email producers have no preference lookup, category enforcement or mandatory-category override contract. Changing a flag therefore does not change delivery in this implementation. All existing operational/security notifications continue under their respective producer rules, and the switches stay out of the Seller settings UI until Phase 8C-5 defines an enforced contract. Inbox read-state continues through the existing `vendor_notifications.read_at` contract. [C6F inbox contract](FACTORY1800_PHASE8C_C6F_SELLER_CUTOVER_CONTRACT.md#vendor-inbox)

## What Windows can deliver now

Wire the scoped profile form in editable states, independent read-only display for approved settings, owned address form, masked bank status and authorized save, document status/expiry/replacement/signing, category permission views, read-only own membership and the existing inbox. Gate rejected edits on 059 and the authoritative capability. 060 adds information to the existing Admin profile only and introduces no Seller endpoint or grant.

Keep approved profile change requests, staff-management actions and preference switches pending their reviewed backend decisions. Use C6G's existing scopes and run owner, member, pending, rejected, under-review, suspended, approved and foreign-account checks in shared staging. [Account permission matrix](FACTORY1800_PHASE8C3_ACCOUNT_PERMISSION_MATRIX.md) · [Admin implementation and proposed extensions](FACTORY1800_PHASE8C3_ADMIN_ACCOUNT_IMPLEMENTATION_REPORT.md)

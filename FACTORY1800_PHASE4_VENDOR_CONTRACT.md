# Factory1800 Phase 4 Vendor contract

Phase 4 adds post-approval category expansion, onboarding submission and account status, and private verification document registration. Admin owns migration [202612180052_vendor_category_expansion.sql](supabase/migrations/202612180052_vendor_category_expansion.sql). Both portals use the same Auth users, vendor identities and taxonomy.

## Shared records and eligibility

| Relation | Role in Phase 4 |
| --- | --- |
| `vendors`, `vendor_users` | Account, owner identity, membership, onboarding progress, submitted and reviewed timestamps, approval and review remarks. |
| `categories` | Admin taxonomy. `parent_id`, `is_active`, `vendor_required_documents text[]` and `vendor_expiring_documents text[]` drive exact category checks and inheritance. |
| `vendor_categories` | Sole approval authority, keyed by `(vendor_id, category_id)`. `approved_at` and `approved_by` record the grant. Existing `review_note` and `corrections_requested_at/by` preserve the onboarding and legacy review path. |
| `vendor_addresses`, `vendor_bank_accounts`, `vendor_agreements` | Existing account readiness inputs. Bank details remain governed by the existing Seller security and persistence contract. |
| `vendor_documents` | Existing document UUID, vendor, type, private object key, review state, remarks, reviewer and `expires_on`. Phase 4 adds nullable `category_request_id`, `replaces_document_id` and `registered_by`. A reviewed record can have one immediate successor. |
| `vendor_category_requests` | Request UUID, unique `CAT-…` reference, vendor, exact category, optional `previous_request`, state, revision, submitted version, reviewer and timestamps. One open request per vendor and category. |
| `vendor_category_request_versions` | Immutable submitted reason, examples, checklist snapshot, submitter and timestamp, keyed by request and version. |
| `vendor_category_request_evidence` | Document UUIDs associated with each immutable submitted version. References keep historical evidence identities in place. |
| `vendor_category_request_events` | Submission and review action, state, version, reason, actor and timestamp. |
| `vendor_verification_commands` | Actor UUID and caller request UUID, original command input and committed result for idempotent retries. |
| `vendor_notifications`, `notifications`, `audit_logs` | Existing Seller and Admin inboxes and protected audit trail. |
| `website_settings`, `storage.buckets`, `storage.objects` | Dedicated private verification bucket configuration and object policy surface. |

Operational access requires an approved account and the exact approved category when the workflow checks its category. An approval of parent Jewellery leaves a child such as Earrings subject to its own approval. An approval of Earrings likewise leaves Jewellery and sibling categories subject to their own approvals. Inactive or broken ancestry prevents new requests and category approval. The Phase 1 dataset submission trigger, Phase 2 assignment eligibility and Phase 3 quotation product eligibility consume the same `vendor_categories` authority. A pending, corrected or rejected expansion has no effect on unrelated grants.

## Seller read and write RPCs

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
| `vendor_document_location(target uuid, evidence uuid)` | `{bucket,path}` after membership, document UUID and private Storage authorization checks. |
| `vendor_onboarding_status(target uuid)` | `{id,status,store_name,business_name,onboarding_step,completed,updated_at,submitted_at,reviewed_at,remarks,submission_blockers,review_blockers,can_edit,can_upload,can_submit,bank_on_file,history}`. History records `id,created_at,action,from_status,status,note` for the latest 100 account events. |
| `vendor_submit_onboarding(target uuid, expected_updated_at timestamptz, request_id uuid)` | `{id,status,updated_at}`. Owner-only. Use the timestamp from a fresh status read after saving all onboarding data. |

For `vendor_category_request_list`, accepted filters are `pending,draft,submitted,under_review,corrections_requested,resubmitted,approved,rejected,history`. Null selects all visible states. `pending` includes submitted and resubmitted. `history` includes approved and rejected. A category filter matches the selected UUID and its immediate children. Date filters use the most recent submission in Asia/Kolkata, inclusive. Drafts without a submission date are excluded by a date range. Search accepts up to 120 characters across reference, business, storefront, category and reason. Pages have 25 entries and sort by latest activity with UUID tie-breaking.

Request header fields are `id,reference,vendor_id,category_id,previous_request,state,revision,version,submitted_at,reviewed_by,decided_at,created_at,updated_at`. The Seller response omits reviewer and actor identities. Detail `category` is `{name,parent_name}`, and `approved_categories` is an array of `{id,name}`. `checklist` includes `blockers: string[]` and `requirements: [{document_type,expiry_required,document_id,filename,expires_on,state}]`. `versions` contain `request_id,version,reason,examples,checklist,submitted_at,document_ids`. `events` contain `id,request_id,action,state,version,reason,created_at`. `documents` and `vendor_documents_status` return `id,document_type,status,filename,mime_type,size_bytes,created_at,reviewed_at,review_note,expires_on,category_request_id,replaces_document_id,replaced_by,preview_available,expiry_required`. Some values can be null and `size_bytes` is a string. Use document IDs as keys and fetch object location only when needed.

### Category lifecycle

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

## Verification and private documents

Admin configures type keys in Catalogue Categories or Subcategories. Required types inherit across active ancestors. Expiry-required types are also required evidence types. Current evidence is the latest matching permissible document for the type, excluding superseded rows. Account-wide documents can satisfy requirements across categories. A category-scoped file is considered for its exact category after submission, including renewal for an approved request. Rejected request evidence stays in history. The live check reports `missing`, `rejected`, `expired`, `unverified`, `expiry_required`, `unavailable` or `verified`. Approval requires verified evidence with a reviewer, an actual authorized private object and a current date where required. Expiry is inclusive in Asia/Kolkata. Document verification alone does not grant category eligibility.

1. Call `vendor_verification_storage({target: vendorId})`. Use its `bucket`, `prefix`, allowed MIME types and byte limit. The Phase 4 limit is the bucket maximum capped at 10 MiB. Supported types are PDF, JPEG, PNG and WebP, restricted by the bucket configuration.
2. Upload with the authenticated Storage SDK and `upsert:false` to a fresh key such as `<vendor-uuid>/<random-uuid>.pdf`. The baseline also accepts the uploading member UUID as prefix. Use a safe unique key with no empty or dot segments. Object metadata must contain a supported `mimetype` and positive `size` within the limit.
3. Call `vendor_register_document` using the exact uploaded key and a fresh operation UUID. Pass null `category_request` for general onboarding or account evidence. Use the request UUID for a category draft, correction or approved request renewal. Account uploads require an eligible member session in draft, pending verification, rejected or approved state. Scoped uploads require an approved account.
4. To replace a reviewed document, pass its ID in `replaces` with the same type and scope. Read the returned UUID as the next version. The previous evidence and review history remain available. To inspect a reviewed or historical document, ask the locator for that document ID and sign with the authenticated client for 60 seconds. Request a new URL when it expires. Keep signed URLs out of persisted form state and inbox payloads.

Admin uses `admin_vendor_document_location(evidence uuid)` → `{bucket,path,type}` and `admin_review_vendor_evidence_dated(target uuid,evidence uuid,operation text,note text,valid_until date default null)` → void. Document operations are `verify_document`, `reject_document` and `replace_document`. Rejection and replacement require a reason and both move the reviewed record to rejected. Verification requires pending evidence or a verified historical record missing a required expiry, plus a real private object. The fresh replacement starts pending. The document review RPC retains its existing distinct audit events.

## Initial onboarding and account status

Use the existing authenticated Seller persistence operations with the following inputs. The readiness RPC evaluates actual saved records.

1. Create a `vendors` draft with `created_by_user_id` set to the Auth owner. Use the existing Seller baseline to establish the corresponding `vendor_users(vendor_id,user_id,role:'owner')` row. Save `store_name,business_name,business_type,business_email,business_phone`; save optional profile fields and `onboarding_step` with existing owner updates. Keep review metadata server-managed.
2. Save complete `vendor_addresses` records for `registered,pickup,return`, each with `address_line1,city,country,postal_code`. Persist bank account holder, bank name and `encrypted_account_number` through the existing Seller bank persistence flow. Keep account numbers and tokens out of previews, logs and Phase 4 responses. For a bank document required under existing rules, register private evidence using the configured type. The current bank review uses Admin attestation and protected evidence.
3. Insert selected exact active categories into `vendor_categories(vendor_id,category_id)` under onboarding membership policies. Omit approval and correction fields. Save an append-only `vendor_agreements(vendor_id,accepted_by,agreement_version)` row with the signed-in owner as `accepted_by`. Upload current account documents and every configured category requirement under the verification bucket using the registration RPC.
4. Read `vendor_onboarding_status` after writes. Show `submission_blockers` to the owner. When `can_submit` is true, send `vendor_submit_onboarding({target: vendorId, expected_updated_at: snapshot.updated_at, request_id: operationId})`. Reload on `40001`. Submission requires at least one pending or verified private business document and all configured types. Admin approval requires verified, valid current evidence and category grants.
5. Use `remarks` and `history` to render correction, rejection and account decisions. Edits and evidence writes remain subject to existing field and membership policies. The updated Seller client should use the submitted RPC for readiness rather than setting status directly. Older clients retain their baseline onboarding transitions.

Persisted account states are `draft`, `pending_verification`, `under_review`, `approved`, `rejected`, `suspended`. Corrections return the account to draft and clear onboarding completion. Submission or corrected resubmission enters `pending_verification`. Admin start opens `under_review`, Admin approve requires full readiness and attestation, and Admin reject requires a reason. Rejection allows the owner to correct and resubmit. Only an approved account can be suspended. Reactivation requires prior approval and current readiness. Existing approved or suspended accounts use category expansion for additional approval. A suspended account retains permitted own status, history, documents and inbox access and existing support behavior. Operational and category mutations remain barred by the respective account-state checks.

## Notifications and access

| Event | Recipient | Destination |
| --- | --- | --- |
| New vendor registration | Admin | `/admin/vendors/<vendor-uuid>` |
| Initial submission or onboarding resubmission | Admin | `/admin/vendors/approvals` |
| Expansion submitted or resubmitted | Admin | `/admin/vendors/categories/<request-uuid>` |
| Legacy onboarding category selection | Admin | `/admin/vendors/categories/legacy` |
| Expansion review started, corrections, approval or rejection | Seller | `/category-requests/<request-uuid>` |
| Submitted document upload or replacement | Admin | `/admin/vendors/<vendor-uuid>?tab=documents&document=<document-uuid>` |
| Document verified, rejected or replacement requested | Seller | `/documents?document=<document-uuid>` |
| Account review or decision including correction, suspension and reactivation | Seller | `/onboarding` |

Read the existing authorized inbox tables. Links require normal session and tenant checks on every access. The Seller request index is `/category-requests`. Legacy category notices use `/onboarding`. Request RPCs emit decision and submission notifications in the same transaction as the event and deduplicate successful retries. A private draft attachment produces no Admin notification before submission.

Admin review requires the existing Admin role with AAL2 and bars self-review. Seller writes authenticate membership and approved operational membership for expansion. The five new request and command relations have RLS enabled and no direct grants to public clients. Protected writes go through RPCs. Seller data remains covered by baseline policies and guards. Storage review signs the authorized private object only, with no service-role credentials in either portal.

## Windows implementation and acceptance

Apply 052 after the canonical Seller baseline, Admin evidence and Storage migrations 023–029, and the existing 039–051 operational migrations in a shared isolated staging project. Generate Seller TypeScript types from that project after schema verification. Use configured private vendor documents and a separate product-media bucket for cross-portal Phase 1 verification. Follow the linked-state findings in the implementation report before any release tooling.

- Implement `/category-requests` and `/category-requests/<request-uuid>` with eligible exact category selection, a resumable draft, editable submission and correction form, live checklist, document association, reapplication and immutable history.
- Implement `/documents` and the `document` deep-link parameter using the storage, registration, status and locator APIs above. Implement `/onboarding` with authorized persistence, blockers, correction history, permitted actions, submission idempotency and bank masking.
- In shared staging, submit a new account, correct and approve it through Admin. Use a second tenant and an AAL1 Admin to verify denials. Load real private files in both portals, verify short URL expiry and confirm that history refers to the original object.
- As an approved seller, apply for another exact category, request corrections, replace expired evidence, resubmit, approve and confirm that existing access persists. Reject a different request and reapply with a new ID. Verify one notice per committed operation and every deep link.
- Exercise a Phase 1 dataset submission, a Phase 2 assignment and Phase 3 commercial quotation selection for the newly approved category. Verify a sibling or parent without its own grant stays unavailable. Recheck suspension, reactivation and concurrent decisions.

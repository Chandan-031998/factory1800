# Factory1800 Phase 8C-C6F.1 Seller onboarding contract

Migration 059 allows an authenticated member to correct the permitted core profile fields of their own rejected Vendor. Keep the existing authenticated Supabase client and direct `vendors` PATCH. The profile write continues to be controlled by RLS and the column allowlist in 057. There is no new profile RPC.

## Read and edit

Resolve the Vendor through the current user's own `vendor_users` row with `select('vendor_id,role,vendors(id,status,store_name,business_name,logo_url)')` and `eq('user_id', user.id)`. Fetch the onboarding status before enabling the form. A creator without a membership can still read their own account status; while rejected, that creator cannot edit the profile until they have an authorized membership.

Use the following explicit projection for profile reads and returning rows:

```text
id,business_name,store_name,business_description,business_type,year_established,website_url,business_email,business_phone,logo_url,banner_url,status,onboarding_step,onboarding_completed,approved_at,updated_at
```

| Fields | Type | Browser operation |
| --- | --- | --- |
| `business_name,store_name` | Required text | Read and write |
| `business_description,business_type,website_url,business_email,business_phone,logo_url,banner_url` | Nullable text | Read and write |
| `year_established` | Nullable integer | Read and write within the existing range |
| `onboarding_step` | Smallint from 1 to 7 | Read and write |
| `id,status,onboarding_completed,approved_at,updated_at` | UUID, text, boolean, nullable timestamptz, timestamptz | Read for identification, state and revision. Filter on prior values where appropriate. |

Only send changed allowlisted fields. Keep workflow status, approval actor/date, review fields, completion, ownership, bank data and document storage locations out of the PATCH. The remaining 057 SELECT grants and the AuthContext projection are unchanged. [057 Seller cutover contract](FACTORY1800_PHASE8C_C6F_SELLER_CUTOVER_CONTRACT.md#account-identity-registration-and-onboarding)

| State | Core profile authorization |
| --- | --- |
| `draft`, `pending_verification` | Existing creator or owning-member update rules apply. Submission from pending verification remains unavailable. |
| `rejected` | `vendor_onboarding_status.can_edit` is true for a current member of that Vendor. The old and new row must remain rejected for the correction policy. An eligible `member` can edit the profile, while the account creator alone can resubmit once ready. |
| `under_review`, `suspended`, `approved` | The core profile remains read-only. Evidence, banking, support and approved operational workflows continue to use their separate state and role checks. |

### Request and response

Example profile correction with a returned version. `vendorId` comes from authenticated membership and `snapshot` is a fresh onboarding-status response.

```ts
const { data: saved, error } = await supabase
  .from('vendors')
  .update({ business_name: 'Corrected Business', onboarding_step: 7 })
  .eq('id', vendorId)
  .eq('status', 'rejected')
  .eq('updated_at', snapshot.updated_at)
  .select('id,business_name,onboarding_step,status,updated_at')
  .maybeSingle()

if (error) throw error
if (!saved) throw new Error('The application changed or is unavailable. Reload before retrying.')
```

A successful response has `{id: uuid, business_name: text, onboarding_step: number, status: "rejected", updated_at: timestamptz}`. The existing database trigger owns `updated_at`. The expected-time filter is a client-side optimistic filter on the authorized database operation. A stale filter or invisible row can yield no match. A denied field or a row failing an RLS check can return SQLSTATE `42501`. Treat a no-match and authorization failures as “application changed or unavailable”, then refresh. Do not infer whether a foreign UUID exists.

## Review, evidence, and submission

| Existing RPC or function | Arguments, result and use |
| --- | --- |
| `vendor_onboarding_status` | `(target uuid) returns jsonb`. Use `id,status,store_name,business_name,onboarding_step,completed,updated_at,submitted_at,reviewed_at,remarks,submission_blockers,review_blockers,can_edit,can_upload,can_submit,bank_on_file,history`. The shape is unchanged. Under 059, rejected `can_edit` requires current membership. Use `remarks`, dated review history and blockers to show rejection reasons and correction requirements. |
| `vendor_verification_storage` and `vendor_documents_status` | Each `(target uuid) returns jsonb`. Use scoped settings for upload and document metadata for selection, expiry, notes and replacement history. |
| `vendor_register_document` | `(target uuid,document_type text,storage_path text,request_id uuid,category_request uuid default null,replaces uuid default null) returns jsonb`. For onboarding use no category request and pass the prior rejected/verified document UUID as `replaces`. Upload a fresh private PDF or supported image under the allowed prefix, then register it. Returns `{id: uuid,status:"pending"}`. The previous record and object remain in authorized history. |
| `vendor-verification-document` | Sign previews/downloads with `{evidence_id,side:"vendor",download?}`. Returns a 60-second signed URL and MIME type. Registered evidence is read through the signer. |
| `vendor_submit_onboarding` | `(target uuid,expected_updated_at timestamptz,request_id uuid) returns jsonb`. Creator-only. Requires `draft` or `rejected`, the current revision and complete evidence. Returns `{id: uuid,status:"pending_verification",updated_at: timestamptz}`. This transitions the application and writes the submission audit event. |

After saving the profile and any documents, refetch `vendor_onboarding_status`. Enable submission only if `can_submit` is true and show the returned blockers otherwise. Use that response's revision to submit.

```ts
const { data: readiness, error: statusError } = await supabase.rpc('vendor_onboarding_status', {
  target: vendorId,
})
if (statusError) throw statusError
if (!readiness?.can_submit) throw new Error('Complete the remaining onboarding requirements.')

const { data: application, error: submitError } = await supabase.rpc('vendor_submit_onboarding', {
  target: vendorId,
  expected_updated_at: readiness.updated_at,
  request_id: submissionRequestId,
})
if (submitError) throw submitError
```

An exact submission retry reuses the request UUID and the original arguments. A new intended submission uses a new request UUID. SQLSTATE `40001` means the profile revision is stale, `23514` means the readiness checks failed, and `22023` means a request UUID was reused for a changed payload. `42501` also covers unauthorized reads or submission by someone other than the creator. Use the RPC results for the status refresh and keep the protected operational routes closed until an independent Admin approves the application.

Banking continues through the existing masked status and encrypted write-only contract. Verification registration and signing, Admin review, ownership and applicant evidence requirements retain their existing behavior. [Phase 4 onboarding and verification](FACTORY1800_PHASE4_VENDOR_CONTRACT.md) · [Phase 8C security](FACTORY1800_PHASE8C_SECURITY_VENDOR_CONTRACT.md)

## Windows C6G and staging

1. Use the explicit profile projection and allowlisted PATCH in the live onboarding service. Remove any direct status/completion/review writes and wildcard fetches from its path. A non-member or locked Vendor should see the authorized read state without edit controls.
2. Wire the rejected form to `can_edit`, the replacement flow to the existing secure upload and signer, and submission to fresh `can_submit` and the versioned RPC. Reload the application on a stale/no-row result and preserve user edits safely for an intentional retry.
3. Reconcile the earlier shared migration history and run the established 056/057 coordinated rollout. 059 needs the 057 Vendor column allowlist and restrictive UPDATE policy, and uses the existing 052 status/submission and verification functions. 058 remains the dashboard contract. After compatible clients and signers are staged, apply 057 and then 059 before enabling rejected core editing. No additional browser grants or Windows migration copy are required.
4. Run the approved/pending/rejected/suspended and foreign-tenant staging matrix against real shared Auth, storage and alerts before release. Confirm the application appears in Pending Approvals with its new name and prior rejection history, and a fresh private preview can retrieve the replacement bytes.

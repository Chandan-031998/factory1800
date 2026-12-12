# Seller Central category verification and private storage

## Production status after the history repair

The production migration history now records 023–027. A read-only comparison found all 36 definitions for 028 already present and matching, with 028 absent only from migration history. The four changed functions reported by the original 023–027 comparison are the replacements included in 028. Use [04_compare_deployed_category_verification.sql](supabase/vendor-rollout/04_compare_deployed_category_verification.sql) to check 028 directly.

After confirming a usable backup and verifying `matched = 36` with an empty `mismatches` array, record the existing 028 schema in history manually:

```sh
supabase migration repair --project-ref xfrrpvwaenbagwdguxbn --status applied 202612110028
```

Rerun the 028 comparison and expect `history_recorded = true`. The production schema already contains the 028 changes. Both private storage settings are still unconfigured.

Migration [202612110028_vendor_category_verification.sql](supabase/migrations/202612110028_vendor_category_verification.sql) is a separate release from the migration-history repair. Test it against a disposable copy of the existing Seller Central schema after 023–027. Keep the production vendor account pending until the actual integration passes and the vendor submits its evidence.

## Original 023–027 reconciliation procedure

After confirming a usable backup, run the three read-only SQL Editor checks listed in the [migration execution checklist](VENDOR_MIGRATION_EXECUTION_CHECKLIST.md) against production. The baseline comparison applies **before** migration 028. With all 96 definitions matching and the history entries absent, execute manually from the Factory1800 repository. The Homebrew CLI installed on this Mac uses `--project-ref`.

```sh
supabase migration list --project-ref xfrrpvwaenbagwdguxbn
supabase migration repair --project-ref xfrrpvwaenbagwdguxbn --status applied \
  202612110023 202612110024 202612110025 202612110026 202612110027
supabase migration list --project-ref xfrrpvwaenbagwdguxbn
```

If zsh reports `command not found: supabase`, use the cached Supabase v3 CLI on this Mac. This version uses `--remote`. Run each line separately in the Factory1800 repository. The middle line is the manual production history repair and requires the same backup and schema-verification checks above.

```sh
"$HOME/.npm/_npx/aa8e5c70f9d8d161/node_modules/.bin/supabase" migration list --remote=xfrrpvwaenbagwdguxbn
"$HOME/.npm/_npx/aa8e5c70f9d8d161/node_modules/.bin/supabase" migration repair --remote=xfrrpvwaenbagwdguxbn --status applied 202612110023 202612110024 202612110025 202612110026 202612110027
"$HOME/.npm/_npx/aa8e5c70f9d8d161/node_modules/.bin/supabase" migration list --remote=xfrrpvwaenbagwdguxbn
```

Re-run `01_verify_deployed_migrations.sql`. All five rows should have `history_recorded = true`, an empty `mismatches` array, and matched counts of 54, 8, 14, 14 and 6. The repair changes tracking entries only. The definitions, RLS and application data should match the baseline, allowing for ordinary business activity between snapshots. Once 028 is applied in a later release, the original snapshot will deliberately differ at four function bodies: `vendor_review_requirements`, `admin_review_vendor_evidence`, `vendor_review_bucket` and `vendor_media_bucket`. A fresh 028 release should be deployed through the normal migration workflow after separate authorisation. [Supabase migration-history repair](https://supabase.com/docs/guides/deployment/database-migrations)

## Configure private Storage

| Existing private setting in `public.website_settings` | Expected content |
| --- | --- |
| `vendor_document_bucket` | Dedicated private bucket for business documents, certificates and bank evidence submitted for review. |
| `vendor_product_media_bucket` | A separate dedicated private bucket for unapproved product media. |

The admin application's environment variables `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY` select the shared project and are independent of bucket IDs. The admin reads bucket IDs from the two private database settings and uses the Storage API with the current authenticated session. No existing config, environment variable or accessible Seller Central source supplied either bucket ID. The production review found only existing storefront buckets. Get the actual IDs and upload conventions from the Seller Central deployment owner before provisioning anything. If there is no established ID, agree new IDs across the two applications before creating buckets.

1. In the isolated Supabase project, provision the confirmed two buckets through the Storage Dashboard or API. Set both to private with versioning disabled. Set MIME allowlists and upload size limits from the confirmed Seller Central file contract. Use fresh dedicated buckets so prior unrelated policies and objects do not share the namespace.
2. Apply 028 to the isolated project. Enter both IDs in **Admin → Vendor Management → Vendor Settings → Private Seller Central storage** using an MFA-authenticated admin. The settings are persisted with `is_public = false`. The migration installs scoped Storage policies and creates zero buckets.
3. Seller Central first establishes a `vendor_users` membership, then uploads with the seller's authenticated session. Store the bucket-relative object key in the existing database record. Use a unique immutable path beginning with `<vendor-id>/` or `<signed-in-member-user-id>/`. Upload with upsert disabled. Use a fresh key and document row for a replacement. Versioning or in-place replacement needs a separate reviewed design. Do not expose service-role credentials in the portal.
4. Link reviewer-facing business, bank and certificate evidence to `vendor_documents` using the actual Seller Central document type keys. A path stored only on a bank account record does not become a reviewer-facing document. Draft product images and media must use the draft bucket and the existing product/media relationship. The admin resolves a signed link only for an authorised database-linked file. The browser requests a 60-second signed URL. Customers have no access to these private buckets. Publish approved media only through a separate trusted publishing flow that rechecks product approval and publishes a distinct copy into the storefront's established catalogue media pipeline. That publishing flow remains outstanding. [Supabase Storage access control](https://supabase.com/docs/guides/storage/security/access-control)
5. Test with the correct seller, another seller, a guest, and an MFA-authenticated admin. Check upload, object ownership, file linking, preview, signed URL expiry, denial of cross-vendor access, evidence replacement and draft-media privacy. Seller updates and deletes are scoped away from these two buckets, so any orphan cleanup should be a separately authorised server operation. Keep these bucket IDs private for their entire lifecycle.

## Category and onboarding workflow

- In the existing Categories editor, set the actual Seller Central type keys under **Required vendor document types**. Enter certificates or other date-bearing types under **Required documents with an expiry date**. Both lists are mandatory, and parent requirements apply to descendants. The jurisdiction-specific requirements and document type keys must come from the business and Seller Central rather than a guessed list.
- The category panel shows the latest upload for each required type, its verification status, its expiry, open blockers and admin remarks. The backend checks submitted business information, owner membership, addresses, bank information, agreement acceptance, current verified private evidence, and active category ancestry. An approval requires every applicable mandatory document, with expiry checked by the India business date. An expiry date is valid through the end of that date.
- Verify a pending file with a date when expiry is required. Previously verified evidence without a date can be updated after an admin reads the expiry from the private file. Replacing expired or rejected evidence requires a new upload and a new record. When a requirement or document becomes invalid, the record of any previous approval is preserved. A new product submission or moderation approval must still pass the updated category checks.
- **Request Corrections** in the category panel changes only the pending request's review notes and sends a Seller Central notification. The vendor uploads replacements and the admin reopens the request as the evidence changes. An approved vendor's other category approvals and account status remain intact.
- For the incomplete onboarding account, use the separate account-level **Request corrections or documents** workflow only when the production setup is authorised. Its remarks are sent with the existing vendor notification, and the vendor can return to draft, submit the missing addresses, documents, bank details, agreement and categories, then resubmit. Successful resubmission returns it to the existing admin queue. The current account's approval still requires complete evidence and normal admin review.

After applying 028 in an isolated release, run [03_verify_category_verification.sql](supabase/vendor-rollout/03_verify_category_verification.sql), the isolated SQL permission test and the actual Seller Central browser workflow. The local database tests cover RLS and RPC behaviour. The real portal's requests, private Storage API signing and expiry, and storefront publication still need integration verification.

# Factory1800 Custom Studio Phase 2

Migration `202612120030_custom_studio.sql` adds the Custom Studio backend. It has been applied and tested in a disposable PostgreSQL environment. It has not been applied to, or verified against, the hosted Factory1800 project as part of this change.

## Data model

| Tables | Purpose |
| --- | --- |
| `customisation_categories`, `customisation_fields`, `customisation_field_options` | Editable form categories, ordered fields and option values. Categories can link to the existing catalogue hierarchy. |
| `product_customisation_settings`, `customisation_settings` | Product eligibility and optional custom category override, Studio availability, quantity limit, attachment limit and abandoned-upload age. Unconfigured published products can use their mapped catalogue category. |
| `customisation_requests`, `customisation_responses` | Customer-owned drafts and submitted requests. Requests reference existing Auth users, products, variants and subcategories. Submitted responses preserve the label, options, validation and value used at submission. |
| `customer_measurements`, `customisation_attachments`, `customisation_status_history` | Per-request measurement snapshot, private file reservations, and append-only status audit. |

The seed imports Phase 1 categories and fields and adds a general **Apparel** category. Add categories, fields and choices in these tables to publish them without a frontend release. Validate defaults against the field type and active choices. One-level visibility rules use a JSON object such as `{"field":"material","value":"silk"}` and refer to an unconditional field in the same section. Field option values are stored independently of display labels. Use `customisation_update_status` as an MFA-authenticated admin for permitted review transitions.

A request starts as a draft under its UUID. Submission locks that row, validates its latest draft revision, checks attachment metadata, writes snapshots and assigns a database-sequence reference such as `F18-CUS-000001`. Repeating submission for the same UUID returns its existing reference. Sequence gaps can occur after rolled-back transactions. Customers can edit a saved draft and cancel a draft or a submitted request before review begins. Quotation, payment, vendor assignment and production are outside this phase.

## Access and storage

- The public RPCs expose active form configuration and eligible published catalogue items. They expose no private requests, measurement data, drafts, settings audit fields or file paths.
- Authenticated customers read their own requests and related rows. Mutations use server-side ownership and state checks. An MFA-authenticated administrator can manage configuration, read records and perform the allowed status transitions. Vendor membership grants no Studio access.
- The migration creates the private `customisation-references` bucket. Files use reserved `customer UUID/request UUID/attachment UUID` names and require ownership, a draft request and a matching reservation. The bucket permits JPEG, PNG, WebP and PDF up to 10 MiB each. The application checks file signatures, filename, MIME and size, and submission checks the persisted Storage metadata. The default request limit is 10 attachments. Upload progress is reported per completed file.
- The customer can remove files from a draft. Submitted files are immutable to customers. Preview and download links are signed for 60 seconds. Cleanup uses the Storage API to delete file bytes before finalising database metadata. [Supabase Storage schema design](https://supabase.com/docs/guides/storage/schema/design)
- Password sign-in happens inside the wizard so the current tab retains its in-memory form and selected files. Browser session storage is limited to the request ID, step, product/category selection, quantity, budget and dates, and allowed design choices. Contact details, free text, measurements and files stay in memory until an authenticated save. After email confirmation, resume in the original tab to keep its in-memory inputs.

## Environment and rollout

1. Use the existing storefront environment values `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY`. An authenticated test or staging project must include the existing Factory1800 catalogue and auth schema. Keep the service role out of frontend environment variables.
2. Inspect the target migration history with `supabase migration list --linked` and `supabase db push --dry-run`. Apply migration 030 to a staging project first. Run `supabase db push` on the intended project only when its dry run lists the reviewed, pending migrations. If earlier migrations were applied through the SQL Editor and their history is missing, reconcile those reviewed definitions before pushing. A manual SQL Editor run applies the file but requires recording it in CLI history separately. The migration adds tables, policies and a bucket and does not reset the database.
3. In Supabase Auth, retain the existing callback redirect and allow the storefront-origin `/auth/callback` URL used by the confirmation emails. Custom Studio adds a sanitized `studio` return query to that callback. Verify the email flow in the hosted project, including the case where email confirmation returns to another tab. [Supabase redirect allowlist guidance](https://supabase.com/docs/guides/auth/redirect-urls)
4. Deploy `customisation-cleanup` with `supabase functions deploy customisation-cleanup`. Set `CUSTOMISATION_CLEANUP_SECRET` as a high-entropy Edge Function secret. The function uses the hosted runtime’s `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY`; these stay server-side. The function authenticates its scheduler using the `x-customisation-cleanup-secret` header.
5. Schedule the cleanup function hourly in Supabase Cron. Configure Vault entries `customisation_cleanup_url` and `customisation_cleanup_secret` with the full function URL and the same scheduler secret. Use the SQL below with Cron and `pg_net` enabled. The job handles up to 100 reservations per run and retries pending removals on later runs. It only claims cancelled drafts or uploads on drafts inactive beyond the configured age, which defaults to seven days. [Scheduling Supabase Edge Functions](https://supabase.com/docs/guides/functions/schedule-functions)
6. Publish the frontend after the migration. Smoke-test customer sign-in, two different customers, upload and signed download, cancellation, an expired draft cleanup run, and a saved draft reopened from **My Custom Orders**.

```sql
select cron.schedule('factory1800-customisation-cleanup', '15 * * * *', $job$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name='customisation_cleanup_url'),
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-customisation-cleanup-secret',
        (select decrypted_secret from vault.decrypted_secrets where name='customisation_cleanup_secret')
    ),
    body := '{}'::jsonb,
    timeout_milliseconds := 30000
  );
$job$);
```

## Verification

- All 6 scenarios in `supabase/tests/custom_studio_phase2.test.sql` passed in disposable PostgreSQL. They cover public configuration, product overrides, validation, private Storage policies, ownership, idempotent references, snapshots, status transitions and cleanup claims. The test rolls back its fixtures.
- All 15 Chromium tests passed with mocked Supabase responses. The 6 Custom Studio tests cover product prefill, conditional fields, guest sign-in, invalid files, multi-file upload, persistence confirmation, draft editing and cancellation, and widths of 320, 768 and 1440 px. The 9 vendor-admin tests passed as regression checks.
- TypeScript, ESLint, all 8 unit tests, and the production build passed. Vite reported a large bundle warning. The mocked cleanup handler passed authorization, retry and deletion-order checks.
- Live Auth email, signed Storage URLs and scheduled file deletion require a hosted staging run. The browser mocks and isolated SQL tests do not exercise the actual hosted GoTrue, Storage or Cron services.

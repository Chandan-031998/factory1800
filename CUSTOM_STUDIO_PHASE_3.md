# Factory1800 Custom Studio Phase 3

Custom Studio is available under the existing admin sidebar at `/admin/custom-studio`. **Migration 031 was created and verified in disposable PostgreSQL. Production rollout is pending.**

## How the workflow runs

1. Open **Customisation Requests**, review a submitted brief, and request more information or add an audited specification amendment if needed. Amendments retain the customer's original field and measurement snapshots. The customer sees the latest amendment.
2. In the request's **Quotations** tab, create a draft with charge line items, separate unit selling prices and internal costs, discount, tax, validity, production duration and advance. Save to calculate the totals on the server. Preview, download or send the saved quotation. Create a revised version from a prior quotation when the customer requests changes.
3. In **My Custom Orders**, the customer can download a sent quotation, accept or decline the current valid offer, or request a revision. The quotation PDF uses the customer-facing projection for both roles.
4. After the customer accepts, save a design version and attach previews or supporting documents. Sending requires at least one completed image upload. The customer approves that specific version or requests changes. Sending a materially changed version before order confirmation requires a new approval. Approved versions and their timestamped decisions remain available.
5. In **Production**, verify the external advance payment and enter its amount and reference. A zero advance can be confirmed at zero. The database requires an accepted quotation, a current customer-approved design and a verified advance before production can start. A confirmed order keeps its approved files and quotation version fixed. Phase 3 records payment verification and does not initiate a payment, capture funds, or issue refunds.
6. Use **Communication** to send a message or private attachment and track read receipts. Internal notes use a separate collection. Sending a quotation, design or message creates a customer account notification with a link to the request. No email sender is needed for this workflow.

## Schema and authorisation

| Database records | What they hold |
| --- | --- |
| `customisation_quotations`, `customisation_quotation_items` | Versioned drafts and sent quotations with backend totals in integer paise. Tax is applied after the discount. An advance is rounded to the nearest paise from the final quotation amount. The accepted-value dashboard total is the value of the accepted quotations. |
| `customisation_designs`, `customisation_design_approvals`, `customisation_workflow_files` | Versioned previews, customer decisions, private object reservations and attachment metadata. |
| `customisation_messages`, `customisation_message_reads`, `customisation_internal_notes` | Customer-visible conversation and per-viewer read receipts, with internal notes isolated from the customer projection. |
| `customisation_production_orders`, `customisation_workflow_events` | Confirmed orders with an accepted quote, approved design, external payment evidence and timestamped workflow events. The order metrics are calculated from production records. |
| Existing Studio categories, product settings, request and status tables, plus `customisation_form_drafts` | Category presentation and limits, product eligibility and supported fields, saved form edits, published fields and historical request snapshots. Configuration changes also use the existing admin audit log. |

The management views and writes require the existing administrator role and AAL2. Customer mutations verify request ownership and the permitted state under a request row lock. Quotation and design decisions are attached to a specific version. Direct table RLS denies customers access to the admin records. Customer reads use a separate projection that excludes internal prices, notes and payment references.

The migration creates the private `customisation-workflow` bucket for design and message attachments. Access depends on the parent request and publication state. The browser uses short-lived signed URLs for downloadable files and makes sent assets immutable to both parties through Storage policies. The existing public `category-images` bucket contains category covers under the `custom-studio/` prefix, with MFA-backed administrator writes to that prefix. Use this public prefix only for category covers. [Supabase Storage access control](https://supabase.com/docs/guides/storage/security/access-control)

## Deployment and configuration

1. Sign in to Supabase CLI and link the intended staging project. Confirm that migration 030 and its prerequisites are applied. Review `supabase migration list --linked` and `supabase db push --dry-run` before pushing. Apply or reconcile any earlier migrations according to their verified history. Run `supabase db push` once its dry run lists only the reviewed pending migrations. This release adds migration 031 and does not reset the database. [Supabase database migrations](https://supabase.com/docs/guides/deployment/database-migrations)
2. Deploy the PDF function with `supabase functions deploy customisation-quotation-pdf`. It uses the hosted `SUPABASE_URL` and `SUPABASE_ANON_KEY`, verifies the calling user, and calls the authorised quotation projection using that user's JWT. Gateway JWT verification is disabled for this function because it performs the user verification itself. The service-role key is unnecessary for quotation PDFs. [Supabase Edge Function authentication](https://supabase.com/docs/guides/functions/auth)
3. Deploy the frontend with the existing storefront Supabase URL and publishable key. In **Custom Studio → Settings**, check quotation validity, advance percentage and standard terms. In **Categories** and **Form Builder**, configure the published fields. In the existing **Products** editor, configure product opt-outs and supported fields where they differ from their category.
4. On staging, submit a test request as a customer and use an MFA administrator to send a quote and design. Check the PDF as both roles, a cross-account denial, Storage previews, the customer's notification link, quote expiry, design revision and the payment gate. Production can be deployed after the hosted smoke test.

## Verification

- Five Phase 3 SQL scenarios and six Phase 2 regression scenarios passed in disposable PostgreSQL. They covered ownership, quote math and versioning, customer-safe PDF data, private files and notes, communication receipts, form publication, design reapproval and locked production transitions.
- All 17 Chromium tests passed against mocked Supabase responses for the two-role quote, PDF, design and production flow, form publishing, and the existing Studio and vendor-admin screens. All 8 unit tests passed. TypeScript, lint and the production build passed, with the existing Vite bundle-size warning.
- The PDF generator produced one-page and six-page documents from synthetic quotations. PDFs use standard Helvetica fonts. Characters outside those fonts' coverage are replaced in the PDF, while the portal retains the original text.
- Hosted Edge Function invocation, real Supabase signed URLs and production rollout remain unverified.

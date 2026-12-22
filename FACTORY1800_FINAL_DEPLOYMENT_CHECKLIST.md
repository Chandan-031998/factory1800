# Factory1800 release checklist

The current storefront launch uses the [core Phase 5 readiness plan](FACTORY1800_CORE_PHASE5_RELEASE_READINESS.md) for prepaid checkout and manual city delivery. The Vendor and shared-platform checks below remain a separate acceptance track.

## Before connected acceptance

- [ ] Confirm access to an explicitly isolated Supabase project, the canonical Windows Vendor repository and its matching Seller migration baseline. Use synthetic customers, two independent Vendors, a suspended Vendor and an independent Admin with TOTP. Obtain a current schema and migration history export through an authorized read-only session.
- [ ] Check version order and checksums. Install the canonical Seller prerequisite sequence at the pre-023 boundary. Resolve conflicts against the real Seller migrations, then replay twice on clean isolated databases. Inspect 048–061 dependencies and apply 062 notification delivery, 063 reviewed profiles and reports, and 064 private dataset originals in order. Install migrations before enabling consuming routes on either app.
- [ ] Verify actual RLS, table and column privileges, function grants, role assurance and durable retry keys. Compare policies for Vendor onboarding, own-member bootstrap, review lifecycle, dataset uploads and financial records. Confirm 057 and 059 remain effective, and verify 064 blocks a direct independent-Admin read of private Vendor Storage while preserving own upload and read.
- [ ] Configure distinct private Vendor verification and draft-media buckets using the scoped Admin settings. Verify bucket privacy, disabled versioning where required, MIME and byte limits, and Vendor key-prefix rules. Check private evidence, supplier originals, support attachments, settlement proofs and legacy invoice objects. Configure the bank-encryption Vault secret only in the trusted backend.
- [ ] Deploy supported functions to isolated staging, including create-order, vendor-verification-document, vendor-dataset-original, vendor-support-attachment, vendor-catalog-invoice, generate-invoice, studio-documents and explicitly enabled Studio functions. Verify actual bearer authentication and service-only access to the Admin dataset locator. Compare real original and ZIP bytes.
- [ ] Use the same isolated Auth/API and public project keys in both browser clients. Verify the browser never receives a service credential, bank ciphertext or an independent Admin dataset object locator.
- [ ] Execute the [connected acceptance matrix](FACTORY1800_FINAL_CROSS_PORTAL_ACCEPTANCE_MATRIX.md). Compare canonical UUIDs, money and quantities across Admin, Storefront, database and Windows. Run retries and concurrency against disposable data only.

## Release validation

- [ ] Validate lint, TypeScript, unit tests, live production build, Edge handler tests, browser fixtures and the database regressions. The live sitemap build must resolve and reach the configured public catalogue endpoint. Offline output only verifies compilation and offline static output.
- [ ] Verify actual Auth MFA, distinct browser sessions, real uploads, authorized download bytes, stale or foreign links, note visibility, successful checkout and authoritative finance reconciliation. Check desktop and mobile with signed-in sessions.
- [ ] Verify delivery suppression for optional notifications and continued mandatory delivery. Exercise Admin, account-wide Vendor and personal Studio read state, recipient and target, after-commit visibility and retry deduplication. External Studio email still depends on its configured relay and runner.
- [ ] Verify Admin pickup, inspection, manual tracking, separate or consolidated shipment and reverse pickup. Carrier aggregator and shipment API remain outside scope.
- [ ] Review staged changes and rollback strategy with the release owner. A UI rollback after the 064 locator cutover requires a compatible forward fix. Broad browser grants are unsuitable as a rollback. Production migrations, data writes and deployments require explicit approval.

## Business decisions outside this release

Staff invitations/removals and ownership transfer need explicit policies and audit authority. Legal entity or ownership changes, individual bank re-verification and settlement holds require a reviewed policy. Supplier self-billing, statutory tax invoice issuance, partial payments, reversals and automated payouts need separate authority. Vendor campaigns and retail price changes remain Admin-controlled. Online provider, SMTP/relay and SMS capability require configuration and authorized acceptance before use.

# Factory1800 Phase 4 Seller Central implementation report

## Phase 5 follow-on — Seller invoice workspace

The existing approved-vendor operational guard now covers live `/invoices`, `/invoices/new`, and `/invoices/:invoiceId` pages. The workspace uses migration 053's six authorized invoice RPCs, resolves the supplier only via `currentVendorId()`, and uses the dedicated private PDF bucket with separate registration and 60-second, version-specific signing. It validates exact integer paise, full eligible fulfilment quantities, the 100-line limit, tax/adjustment arithmetic, and server-provided history.

`/invoices/<uuid>` is accepted as a validated Vendor notification destination. If migration 053 or its bucket is not present, the connected workspace displays the returned dependency error and does not fabricate invoice data or successful mutations. Shared staging still requires migration 053, its private bucket/policies, and authenticated two-tenant Storage acceptance before VEN-036–038 may be reported end-to-end complete.

The requested authoritative Phase 4 contract, Admin implementation report, and migration 052 were missing from this repository. The pasted RPC signatures were used as the only implementation reference; no backend signature was invented.

## Local implementation

- Added scoped client functions for category permissions, category-request list/detail/commands, document status/location, and onboarding status.
- Added Category Requests and Documents workspace components implementing the supplied read RPCs, request create/submit/reapply path, short-lived signed document preview, and honest missing-backend errors.
- No direct category approval writes, document path fabrication, public Storage access, migrations, RLS changes, or Admin RPCs were added.

## Connected local routes

`/category-requests` and `/category-requests/:requestId` are now under the existing approved-vendor operational guard. `/documents` renders the authenticated account-level Documents workspace. The existing Catalogue sidebar Category Requests entry and safe notification destinations therefore resolve to live components. When migration 052 RPCs are unavailable, the workspace renders its explicit backend-dependency errors rather than fabricating records or mutations.

## Required Admin/staging actions

Provide the migration 052 and authoritative Phase 4 documents, stage canonical Seller/Admin migrations, configure private verification storage, and verify two-Vendor tenant isolation, document registration/replacement, corrections/reapply, and onboarding status/submission before enabling the routes.

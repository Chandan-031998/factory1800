# Phase 3 commercial supply quotation contract

Commercial quotations cover ordinary catalogue supply at agreed **per-unit** prices. The default reference quantity is one. Reference quantities and indicative totals carry no purchasing commitment. Separate Custom Studio supplier quotes, Studio customer-facing quotes and the legacy vendor custom-request records retain their existing identities and contracts.

## Authoritative records

All new records live in the `public` schema with RLS enabled and no direct grants to browser roles. Admin and Vendor clients use the RPCs below.

| Table | Columns and relationships |
| --- | --- |
| `commercial_quotes` | `id uuid`, generated unique `reference text` such as `CSQ-42`, `vendor_id uuid → vendors`, `initiated_by uuid → auth.users`, `initiator text` (admin/vendor), `state text`, `revision integer`, `latest_version uuid`, `accepted_version uuid`, and creation/update timestamps. Version pointers reference `commercial_quote_versions`. |
| `commercial_quote_versions` | `id uuid`, `quote_id uuid`, nullable sequential `number integer`, `base_version uuid`, `author_party text`, `author_id uuid`, `subject text`, `quote_date date`, `valid_until date`, `terms text`, `shared_notes text`, `tax_terms text`, `vendor_business text`, and `sent_at timestamptz`. A private draft has null number and sent time. Sent versions and their line snapshots are immutable through the client contract. |
| `commercial_quote_lines` | `id uuid`, `version_id uuid`, `line_number integer`, one of `catalogue_id uuid → products` or `submission_id uuid`, optional `dataset_event_id bigint → vendor_dataset_events`, optional `variant_id uuid`, optional internal `baseline_assignment uuid → catalog_vendor_assignments`, `snapshot_name text`, `sku text`, optional `variant_name text`, `unit_price_paise integer`, `reference_quantity integer`, `preparation_days integer`, `customization boolean`, `notes text`. Variant identity belongs to the selected catalogue or dataset domain. |
| `commercial_quote_internal_notes` | `version_id uuid` primary key and `note text`. Admin projection only. Printable documents omit the notes for all roles. |
| `commercial_quote_events` | `id bigint`, quotation and version references `quote_id`, `version_id`, `action text`, `actor_party text`, `actor_id uuid`, optional `reason text`, and timestamp. Vendor projection omits actor UUID. Draft edits create no shared events or notices. |
| `commercial_quote_applications` | `line_id uuid` primary key referencing the accepted line, `assignment_id uuid`, `product_id uuid`, nullable `previous_assignment uuid`, `applied_by uuid`, and timestamp. The assignment is owned by the existing 050 commercial/availability workflow. |
| `commercial_quote_requests` | `actor uuid`, `request_id uuid` composite primary key, protected command `input jsonb` and `result jsonb`. Used for safe exact replay of a successful command. |

Each version has 1–50 distinct product/variant lines. Money is **positive integer paise** (maximum 2,147,483,647 per unit). Entering decimal INR must use exact text-to-paise conversion with at most two decimal places. The eligible dataset picker rounds the existing decimal INR `vendor_products.vendor_price × 100` to integer paise at the database boundary for an optional suggestion. No catalogue retail price is returned. Reference quantity is an integer, 1–10,000. Preparation time is whole days, 0–365. `total_paise` is unit price × reference quantity, summed across lines. Free-text price inclusion terms may explain tax treatment without calculating an invoice or tax liability.

Dataset choices require the selected approved Vendor, the exact eligible category, an approved submission and a recorded approve event. On send the server captures the latest event and canonical name, SKU, variant and other line values. A Vendor can use only its own current assignment for a catalogue product. An independent AAL2 Admin can also quote unassigned or differently sourced catalogue products if the intended Vendor is eligible for the exact category and the product has an active variant. Validation runs again on send. Comparisons and printing use stored snapshots.

## RPCs and payloads

Use `side: "vendor"` and the caller's approved `supplier` UUID from Seller Central. The server validates the party and account with current Auth membership. Use the authenticated publishable-key client. Admin operations use `side: "admin"` with role and AAL2. A quote is shared with the counterparty only after its first send.

| RPC | Authorized behavior |
| --- | --- |
| `commercial_quote_list(side text, supplier uuid default null, tab text default 'all', search text default '', from_date date default null, to_date date default null, page_number integer default 1) → jsonb` | `{count,counts,rows}`, 25 rows. Tabs `all,received,sent,draft,awaiting_vendor_response,awaiting_admin_response,revision_requested,accepted,rejected,closed`. Received/Sent follow the latest sent author relative to the caller. Draft counts include the caller's own counter-drafts. Dates are inclusive quotation dates. Search matches reference, vendor, subject, product or SKU. A Vendor must pass its own supplier UUID. |
| `commercial_quote_detail(target uuid, side text, supplier uuid default null) → jsonb` | Header identity, effective state, initiator/latest party, responsibility, revision, latest and accepted version IDs, `offer_eligible`, `versions[]`, `events[]`, `applications[]`. Versions include canonical snapshots, exact amounts, dates, shared terms and base relationship. Sent versions plus the caller's active draft are returned. Internal notes, actor UUIDs and baseline assignment IDs are excluded from Vendor responses. |
| `commercial_quote_products(supplier uuid,side text,search text default '') → jsonb` | Up to 30 eligible `{id,kind,name,sku,suggested_paise,variants:[{id,sku,name}]}` choices. `kind` is `dataset` or `catalogue`. Use search to narrow. |
| `commercial_quote_command(target uuid,supplier uuid,side text,action text,expected_revision integer,expected_version uuid,request_id uuid,body jsonb default '{}') → jsonb` | Validated mutation. Response `{id,reference,revision,state,version_id,assignment_id}`. Empty target begins a new quotation with revision 0 and null expected version. Subsequent operations require the last-read revision and latest version ID. Apply requires the accepted version. |
| `commercial_quote_review_context(target uuid,line_id uuid) → jsonb` | Admin only. Accepted version, exact supplier and line terms, variant-scope flag, eligible catalogue target IDs and the current assignment for each target. Used before explicit application. |

Example Vendor send request

```json
{
  "target": null, "supplier": "<own-vendor-uuid>", "side": "vendor", "action": "send",
  "expected_revision": 0, "expected_version": null, "request_id": "<unique-request-uuid>",
  "body": {
    "subject": "Linen shirt supply terms", "quote_date": "2026-12-18", "valid_until": "2027-01-18",
    "terms": "Pack flat", "shared_notes": "Standard packaging included",
    "tax_terms": "Price inclusion to be confirmed",
    "lines": [{ "kind":"dataset", "product_id":"<own-approved-submission-uuid>", "variant_id":null,
      "unit_price_paise":34567, "reference_quantity":1, "preparation_days":3,
      "customization":false, "notes":"Natural linen" }]
  }
}
```

Example response

```json
{"id":"<quotation-uuid>","reference":"CSQ-42","revision":1,"state":"awaiting_admin_response",
 "version_id":"<sent-version-uuid>","assignment_id":null}
```

Use the same body for `save_draft` and `send`. An Admin may add `internal_note`. Seller clients must omit it. For `request_revision`, `reject`, or `withdraw`, send `{"reason":"At least three characters explaining the decision."}`. For `accept` send an empty body. Fresh command attempts use fresh request UUIDs. Exact retries after an uncertain result keep the original UUID and payload. A successful replay returns the original result without a second mutation or notification. Conflicting payload reuse fails. On SQLSTATE `40001`, reload and ask the operator to confirm against the current offer.

## State machine

| Current state | Party and transition |
| --- | --- |
| Draft | Initiator may save privately, send first offer or withdraw. Send creates version 1 and assigns responsibility to the other party. |
| Awaiting vendor/admin response | Latest recipient may save a private counter-draft, send a counteroffer, request a revision, accept or reject. Latest author may withdraw. Counteroffer creates a new sent version and transfers responsibility. |
| Revision requested | Latest author may prepare and send a revised offer or withdraw. Acceptance is disabled until fresh terms are sent. |
| Accepted | Terminal negotiation state recording exact accepted version. Independent Admin may apply eligible accepted lines explicitly. |
| Rejected / withdrawn | Terminal. Decisions on earlier versions fail. |
| Expired | Effective state while a sent open offer is past its inclusive validity date in Asia/Kolkata. It is derived from stored state and date, with no background job. Decisions and withdrawal fail. |

Each command locks the quotation row before comparing state/revision. A send assigns the next version number under that lock. A competing accept or counteroffer starting with the same revision fails stale if the other command commits first. Acceptance rechecks product, dataset and assignment eligibility. Dates are checked server-side. Quotation date cannot be future-dated and validity cannot exceed 365 days from submission. Acceptance is independent of orders, inventory, invoice and financial ledgers.

## Agreement application and legacy coexistence

After acceptance, Admin previews the accepted line and current eligible assignment. The apply command uses `body: {line_id, product_id, expected_assignment_id}`. A catalogue line must target its exact product and original assignment baseline. A dataset line requires an active 050 provenance link for the exact approved dataset version. Admin completes missing provenance or catalogue creation manually before application. Variant-specific prices remain valid negotiable terms, but the existing product-wide supply-price schema cannot apply them. The application rejects that mapping rather than replacing it with a product-wide price.

Application calls the existing `admin_save_catalog_assignments` atomically. The current assignment is expected by UUID, and conflicting pending quick proposals must be resolved before application. A material change creates a version requiring supplier confirmation. Identical terms can reuse the current assignment and retain its confirmation. Existing reservations and historical order price snapshots are preserved. The same accepted line cannot be applied twice, and two lines in the same accepted version cannot target the same catalogue product. Quick assignment proposals remain available for ordinary assignments. A conflicting price cannot be proposed or approved through the quick path on an applicable accepted agreement or a quotation-backed active assignment. Use a new bilateral agreement or an explicit, audited assignment replacement.

## Printable document and notifications

Render a **sent version by ID** from the authorized detail response. Use only shared fields, `vendor_business` (stored as of send), Factory1800 identity, quotation reference, version number/status, dates, SKU, shared line terms, and indicative totals. Label the document **Commercial Supply Quotation — Not a Tax Invoice or Purchase Order**. Indicate acceptance only if the version equals `accepted_version`. Browser Print / Save PDF is sufficient. Admin route is `/admin/vendors/quotations/<quotation-uuid>/print/<version-uuid>`. There is no public document object, arbitrary path or Edge Function requirement. Do not render `internal_note` in any document.

New send, counteroffer, requested revision, acceptance, rejection, withdrawal and application use existing inboxes. Vendor destination is `/commercial-quotations/<quotation-uuid>`, with the version number identified in the notification text. Admin destination is `/admin/vendors/quotations/<quotation-uuid>`, with quote and version UUIDs in notification data. A changed/new assignment continues to send the 050 confirmation notification at `/assigned-products/<assignment-uuid>`. Draft actions and exact retries send no additional notice. Keep Studio `/quotes` separate.

## Migration and Seller acceptance

Load the canonical Seller baseline and Admin migrations through 051 in a disposable or approved isolated project. Dependencies include Vendor authorization (023, 047), assignment and notification infrastructure (039, 040), approved dataset events (049), and provenance with assignment notices (050). Admin owns these migrations. The current linked read-only audit found objects from 048, 049 and 050 with no corresponding recorded history. Verify each definition and grant before an authorized reconciliation. Keep production migration and private Storage changes out of this phase.

On Windows Seller Central:

1. Add the commercial list, own quote detail, private editor and printable version view under the new route. Use the scoped RPCs for lists, version comparisons and decisions. Preserve Custom Studio and legacy quote navigation.
2. Test a Vendor-initiated quote with one line, an Admin quote with multiple lines, both counteroffer directions, revision request, latest-offer acceptance, rejection and withdrawal. Reopen prior sent versions and verify unchanged prices and exact total paise.
3. Test two approved vendors, a suspended vendor and an Admin lacking MFA. Confirm draft and internal-note privacy, foreign-scope denial, seller notification deep links, stale/expired decisions, exact retry and a checkout against the confirmed resulting assignment.
4. Verify printable sent/accepted versions from both roles and exclude all private notes. Confirm accepting alone creates no purchase, customer, inventory, invoice or financial records. Verify explicit application affects only new assignments with the relevant reconfirmation gate.

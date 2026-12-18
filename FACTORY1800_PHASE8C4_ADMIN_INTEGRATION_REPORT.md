# Factory1800 Phase 8C-4A Admin integration report

Phase 8C-4A is implemented and verified locally. The [Windows Seller integration contract](FACTORY1800_PHASE8C4_SELLER_INTEGRATION_CONTRACT.md) defines the receiver behavior, and the [route matrix](FACTORY1800_PHASE8C4_CROSS_PORTAL_ROUTE_MATRIX.md) identifies the canonical UUID for each record.

## Admin changes

| Area | Result |
| --- | --- |
| Support | The Admin create form searches and pages through eligible records for the selected Vendor and kind. The nine destinations use the related record’s UUID. Creation and reopening a ticket’s relation still use the server authorization and eligibility predicate. A deleted or inaccessible relation removes the link from the ticket projection while preserving the conversation. |
| Assignments | `/admin/vendors/assignments/:id` loads the exact active or ended assignment. Curated product editing uses its own UUID. An ended assignment remains read-only and shows its original supply terms and end reason. |
| Returns | The Admin list opens `/admin/vendors/returns/:id`. The exact case opens independently of filtering and pagination, and can link to the Vendor fulfilment and its associated customer return. `/admin/returns?selected=:id` reads the exact customer return by UUID and links back to the associated Vendor cases. The existing reverse-pickup tools operate on that selected customer return. |
| Orders and logistics | The shipping queue opens the shipment row on the underlying Vendor fulfilment. Exact item links use the curated product or owned submission and assignment; the order keeps its existing quantity and agreed price snapshots. Independent Admins see links to associated return cases, applicable structured invoice lines and canonical catalogue settlement entries. The existing fulfilment view links to its separate customer order and retains pickup, inspection and shipping actions. |
| Studio and quotations | The legacy custom-request list provides an entry to current Studio. A Studio support relation opens the submitted Studio request and its assignment context. Commercial supply quotation UUIDs open the Phase 3 workspace. Legacy quotation UUIDs open a read-only archive header at `/admin/vendors/quotations/legacy/:id`; the legacy request UUID remains visible where present. |

## Shared contracts

Migration [061](supabase/migrations/202612180061_vendor_record_navigation.sql) applies after the existing stack through 060. It adds three authenticated RPCs and adjusts the existing support relation validator and Admin fulfilment projection. It introduces no table grants or policy changes.

| Signature | Projection and scope |
| --- | --- |
| `vendor_support_record_candidates(side text,supplier uuid,kind text,search text default '',page_number integer default 1) → jsonb` | `{count,rows:[{id,label,reference}]}`. Independent MFA Admin for the selected Vendor or approved Vendor member. The query uses the same ownership and eligibility checks as support creation and detail. |
| `vendor_return_record(target uuid,side text) → jsonb` | `{id,reference,status,created_at,vendor_order_item_id,vendor_order_id,order_number,product_name,variant_description,quantity}` for the approved owning Vendor. Same-Vendor item and order references are verified before emitting fields. Admin additionally receives `vendor_id,customer_return_id` when authorized, with the customer return matched to the fulfilment’s parent order. |
| `admin_vendor_archived_record(target uuid,kind text) → jsonb` | Independent Admin MFA. `assignment` returns the existing assignment projection plus `vendor_id`. `legacy_quotation` returns `{id,vendor_id,request_id,status,proposed_customer_price,currency,estimated_delivery_days,valid_until,created_at}`. |
| `admin_vendor_order_detail(target uuid) → jsonb` | Existing order, item, history and shipment data plus item fields `catalog_product_id,related_assignment_id,related_submission_id` and independent-Admin-only `related:{returns:[UUID],invoices:[{id,reference}],settlements:[UUID]}`. The invoice link uses the invoice version tracked by the header, or the first draft where accessible to Admin. Settlement links require a same-Vendor catalogue earning on the exact fulfilment. |

The new Vendor return projection was necessary because a case can outlive the bounded fulfilment history. It carries the order’s item labels and quantity without exposing contact information or evidence. The existing authorized Studio portal supplies the necessary request and assignment IDs. The shared picker avoids deriving eligibility from module lists that can omit historical records or include drafts. The locally modeled legacy quote table has no Seller read policy. Windows uses the availability behavior in the handover until a Seller archive is separately authorized.

## Local verification

| Check | Result |
| --- | --- |
| `npm run lint` | Passed with zero warnings. |
| `npm test` | 32 tests passed across 12 files. |
| `npm run build` | TypeScript and Vite completed. The live sitemap step failed with DNS `ENOTFOUND` for the configured Supabase host. `SEO_OFFLINE=1 npm run build` passed, including offline sitemap generation. Vite reported a chunk larger than 500 kB. |
| Disposable PostgreSQL | Migration 061 applied to a fresh clone of the modeled baseline through 060. All 13 rollback suites passed, covering navigation, support, security, rejected onboarding, account settings, catalogue assignment and fulfilment, commercial quotations, Studio manufacturing and commerce, invoices, settlements and category expansion. |
| Playwright Chromium fixture tests | 26 passed across support, commercial quotations, Studio management, supplier invoices and catalogue settlements. The Admin support suite covers all nine exact link destinations, historical assignment and return focus, legacy quotation routing, missing return handling, lookup outside the customer return page and shipment focus. |
| `git diff --check` | Passed. |

The [navigation SQL fixture](supabase/tests/vendor_record_navigation.test.sql) covers all nine kinds through the actual support command, old return cases beyond the first page, the Vendor’s own Studio assignment, a cross-Vendor item relation, stale/deleted cases, record UUID substitution across workflows, non-approved support, and the Admin MFA and independence gates.

Windows was outside this workspace. Apply the documented picker and focus requirements there, and exercise both portals with real accounts in shared staging before release. Work was local, with no hosted migrations, production data changes or deployments.

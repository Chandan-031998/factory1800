# Factory1800 Phase 7 Vendor Support contract

Use the shared Auth session for `/support`, `/support/new` and `/support/<ticket-uuid>`. A ticket is submitted immediately on success. The UUID is used by both portals. The display reference is `VST-…`.

## Data and authorization

Migration [202612180055_vendor_support_workspace.sql](supabase/migrations/202612180055_vendor_support_workspace.sql) reuses `vendor_support_tickets` and `vendor_support_messages`. It adds reference, origin, optimistic revision, related record identity, per-side incoming revision, and message role. The dedicated attachment metadata table links an original to the ticket and, for a reply, to its message. The read-state table keys each seen revision to the user, ticket and side. Existing `audit_logs`, `vendor_verification_commands`, `notifications` and `vendor_notifications` provide history, idempotency and inbox delivery.

Support requires membership through `vendor_users`. The same access applies to draft, pending, approved, rejected and suspended vendor accounts while their membership remains active. An approved member can link and view an independently authorized operational record. Other members can submit a plain support ticket and reply to existing conversations, including ones with hidden operational links. Admin requires the existing admin role and AAL2 and cannot act on their own supplier. Anonymous requests are denied.

Sender ID and sender role come from the verified session and authorized side. Vendor projections return role labels and shared content only. Staff user IDs, raw attachment paths and unrelated business records are absent. There is no internal-notes feature. Resolution notes and other changed-status reasons are shared with the Vendor.

Old records retain their identifiers, ticket content, messages and audit history. Roles that cannot be verified on old messages appear as `legacy`. Old attachment paths appear as a legacy-file indicator. The old Admin mutation RPC is retired for browser clients. The old Admin read RPC remains as a bounded adapter to the authorized detail response. Older Seller clients must switch from direct table writes and reads to the RPCs. Row/table grants and a trigger guard protect against the old direct-write or definer paths.

## Named RPCs and responses

Call through Supabase PostgREST. Use ISO dates and UUID strings. Seller sends `side: "vendor"` and the vendor UUID for the list, configuration and command calls.

| Signature | Response |
| --- | --- |
| `vendor_support_config(side text, supplier uuid default null)` | `{categories,priorities,states,related_types,attachment_max_count,attachment_max_bytes,attachment_mime_types}`. Category and related type objects map keys to display labels. Select only values returned by the server. |
| `vendor_support_list(side text, supplier uuid default null, search text default '', category_filter text default null, priority_filter text default null, status_filter text default null, from_day date default null, through_day date default null, page_number integer default 1)` | `{count,rows,summary}`. Each page contains up to 25 rows, ordered by descending activity with UUID tie-break. |
| `vendor_support_detail(target uuid, side text, before_message uuid default null)` | `{ticket,messages,next_before,actions,history}`. The target is the ticket UUID. Each page has up to 30 chronological messages. |
| `vendor_support_command(target uuid, supplier uuid, side text, operation text, expected_revision integer, request_id uuid, body jsonb default '{}')` | `{id,reference,status,revision,message_id}`. `message_id` is null except for a reply. |
| `vendor_support_mark_read(target uuid, side text, seen_revision integer)` | Void. Stores the greatest valid viewed revision for the authenticated actor and side. This does not update the ticket or send a notice. |

List records expose `id,reference,vendor_id,subject,category,priority,status,created_at,updated_at,store_name,unread`. Search matches reference, subject and vendor business or store name. Date filters are inclusive in Asia/Kolkata and use creation date. Summary includes `total,open,in_progress,awaiting_vendor,resolved,closed,urgent,unread` after Vendor, search, category, priority and date filters. Status filters the result rows, including the special `unread` filter. Unread is based on the latest incoming revision and the individual user’s read receipt. Legacy tickets start without a fabricated unread count.

Detail `ticket` contains the list fields plus `origin,description,revision,related,attachments`. `related` is null or `{kind,id,product_id}` where only an assignment uses `product_id`. Each attachment is `{id,filename,mime_type,size_bytes}`. Messages contain `id,body,author_role,created_at,legacy_attachment,attachments`. Supply `next_before` from one page to load the preceding page. An invalid or foreign message cursor is rejected. Display `history` as the latest 100 relevant events with `id,created_at,action,side,previous_status,status,priority,reason`. Older events remain in the audit log. `actions` contains `reply,reopen,priority,statuses` and reflects each party’s authority.

## Commands and transitions

Every command requires a fresh UUID for a new intent. An identical retry by the same user returns the committed result and creates no second ticket, message, update or notification. A different payload for that UUID returns `22023`. A stale revision returns `40001`; reload the ticket before retrying a different command. Scope or role denials return `42501`. Ineligible actions and malformed inputs normally return `22023`. Attempting to register an object key twice can return `23505`.

| Operation | Inputs and policy |
| --- | --- |
| `create` | Both sides. `target:null`, revision 0. Body `{subject,description,category,priority?,related_kind?,related_id?,attachments?}`. New tickets are open. Subject 3–160 chars and description 1–4,000 after trimming. Priority defaults to `normal` and must be `low,normal,high,urgent`. Supply both related fields or omit both. |
| `reply` | Both sides in open, in progress or awaiting Vendor. Body `{body,attachments?}`, with body 1–4,000 characters after trimming. A Vendor reply in `awaiting_vendor` automatically changes to `in_progress`. |
| `status` | Admin only. Body `{status,reason?}`. Open can move to in progress, awaiting Vendor or resolved. In progress and awaiting Vendor can move to each other or resolved. Resolved can close or reopen to open. Closed can reopen to open. Resolving, closing and reopening require a reason. |
| `priority` | Admin only while the ticket is not closed. Body `{priority,reason?}`. Priority must change to another permitted value. |
| `reopen` | Vendor only on a resolved ticket. Body `{reason}`. Opens the same ticket. Only Admin can reopen a closed ticket. Vendor can submit a new ticket for a closed matter. |

Reasons are at most 2,000 characters. Resolved and closed tickets reject replies until reopened. Expected revisions serialize changes and replies against the same ticket. Ticket history records every change of state. Reply bodies remain immutable. Read receipts use the revision rendered on screen. Refresh when returning to a conversation and poll the newest page periodically while it is open.

```ts
const { data, error } = await supabase.rpc('vendor_support_command', {
  target: null,
  supplier: vendorId,
  side: 'vendor',
  operation: 'create',
  expected_revision: 0,
  request_id: operationId,
  body: {
    subject: 'Document review follow-up',
    description: 'The corrected registration image is ready for review.',
    category: 'document_verification',
    priority: 'normal',
    attachments: [{ path: uploadedKey, filename: 'Registration.png' }],
  },
})
// { id, reference: 'VST-…', status: 'open', revision: 1, message_id: null }
```

## Attachments and signing

1. Check configuration. Each submission or reply accepts up to 4 files of at most 5 MiB each, with MIME `image/jpeg`, `image/png`, `image/webp` or `application/pdf`. Reject empty files, invalid MIME and non-basename filenames. Preserve the original filename separately in `filename`.
2. Upload through the authenticated Storage client to the private `vendor-support-attachments` bucket with `upsert:false` and the actual MIME. Use `<vendor-uuid>/<auth-user-uuid>/<scope-uuid>/<random-file-uuid>.<ext>` with canonical lower-case extensions `jpg,png,webp,pdf`. For creation the scope is the command’s request UUID. For reply the scope is the ticket UUID.
3. Send uploaded `{path,filename}` values with the command. The server validates ticket/vendor scope, actor, owner, object age, extension, MIME, size and uniqueness. Registration is atomic with creation/reply. Uploads alone create no ticket or notice. An object may be attached for 24 hours after upload. Keep the request UUID and upload keys for an exact retry. Sync registered attachment IDs from the resulting detail.
4. Preview an image or download a file by invoking `vendor-support-attachment` with `{ticket_id,attachment_id,download?:boolean}` and the same authenticated session. Response is `{signed_url,expires_in,mime_type,filename}`. The expiry is 60 seconds and PDFs always download. Open images with no referrer. Request a new link after expiry. Keep URLs out of persistent logs and app state. The function verifies the access token, then calls a service-only resolver holding the exact ticket/object identifiers. No browser RPC exposes a raw Storage locator.
5. Clients cannot overwrite, delete or list private originals. Abandoned objects remain private. For cleanup, use a separately authorized trusted maintenance job to dry-run objects older than 48 hours with no registration row in `vendor_support_attachments`. Recheck registration before deleting with the Storage API. The 24-hour attachment window prevents a late submission from registering an object past that cleanup boundary. Preserve attached originals and keep the historical metadata. No cleanup job or deletion is enabled by this phase.

## Business record deep links

Only exact owned records may be linked. Opening a link uses the destination module’s authorization. Support can store the reference and conversation only.

| Kind | Admin | Windows Seller target |
| --- | --- | --- |
| `product` | `/admin/vendors/products/<id>` | `/products/<id>` |
| `assignment` | `/admin/products/<product_id>/edit` | `/assigned-products/<id>` |
| `order` | `/admin/vendors/orders/<id>` | `/orders/<id>` |
| `quotation` | `/admin/vendors/quotations/<id>` | `/commercial-quotations/<id>` |
| `studio` | `/admin/custom-studio/requests/<id>` | `/custom-requests?request=<id>`, resolve own Studio request |
| `return` | `/admin/vendors/returns?vendor=<vendor>&q=<id>` | `/returns?case=<id>`, focus the permitted case |
| `invoice` | `/admin/vendors/vendor-invoices/<id>` | `/invoices/<id>` |
| `settlement` | `/admin/vendors/settlements/<id>` | `/settlements/<id>` |
| `category_request` | `/admin/vendors/categories/<id>` | `/category-requests/<id>` |

Studio uses the request UUID and verifies the Vendor assignment. Commercial quotation and structured invoice links require sent or submitted evidence. Category request links exclude private drafts. Seller deep links marked with a query parameter require the corresponding focus behavior in Windows.

## In-app delivery and shared staging acceptance

Vendor ticket, reply and reopen notices go to independent Admin recipients with `notifications.data.url = /admin/vendors/support/<ticket-uuid>`. Admin initiation, reply, status, resolution, closure, reopening and priority notices use `vendor_notifications.destination = /support/<ticket-uuid>`. In-app notices contain the reference, not the message, reason or file. A retry sends one committed notice. The notification read state remains separate from conversation unread counts.

- Regenerate Seller types after applying 055 to isolated staging with the canonical baseline and migrations through 054. Enable the new Edge Function in that same environment. Use the standard shared Auth project and browser key. The service credential stays exclusively in the function environment.
- Connect the three Seller support routes to the scoped configuration, list, detail, command and read-state RPCs. Use status actions and origins returned by the server. Render older message pages with the cursor and newest-page refresh.
- Test an Admin-initiated ticket, a Vendor-initiated ticket, two-way replies, resolution, closure, reopening, recipient-specific notifications and duplicate retries. Test a pending, rejected or suspended member and a second Vendor.
- Upload and retrieve real JPEG, PNG, WebP and PDF files in staging. Verify signed URL expiry, incorrect MIME/size and cross-tenant denials, restrictive raw bucket access, and the approved private cleanup procedure.
- Validate all related-record links in the Windows UI, particularly Studio and returns, and prove that a non-approved user cannot reach operational data through support.

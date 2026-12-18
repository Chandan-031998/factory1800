# Factory1800 Phase 7 implementation report

Phase 7 covers VEN-046 and VEN-047. Admin can submit a ticket for a selected vendor, work the ticket queue, reply, change priority and status, preview images, download private attachments, resolve, close and reopen conversations. Vendor members can submit and reply through the shared contract, including while their account is pending, rejected or suspended.

## Existing behavior and implemented controls

| Finding | Phase 7 result |
| --- | --- |
| The old Vendor policies permitted membership-scoped direct ticket mutations. | The new RPCs handle all browser ticket writes and updates. Protected table grants are revoked. A guard also rejects older user-originated definer writes that would bypass the new lifecycle. |
| Migration 024 checked the claimed message author against the session. Its old guard could allow the author to edit or delete a sent message. | The command sets sender identity and party. Sent messages are immutable. Admin operations require the existing admin role and AAL2, with independent Vendor scope. |
| The old Admin form updated priority and state in one write without explicit transition edges or required closure and resolution reasons. | Tickets use strict transitions and optimistic revisions. Vendor replies satisfy the awaiting state. Vendors can reopen resolved tickets with a reason, and Admin can reopen resolved or closed tickets. |
| Older notifications covered ticket insertion and Admin updates. Vendor replies lacked the complete event and deep-link contract. | Scope-checked, idempotent Admin and Vendor notification delivery covers creation, replies and decisions. Individual read receipts track incoming activity independently of the notification inbox. |
| Legacy attachment paths lacked a verified ticket-to-object resolver. | A dedicated private bucket accepts registered JPEG, PNG, WebP and PDF files. The Edge signer accepts only an authenticated ticket and attachment UUID. Legacy files remain identifiable in history without treating old paths as authorized originals. |
| Related business records were missing from the support workflow. | The server validates nine record types against vendor ownership. Vendor readers must independently qualify for operational access. Support stores references, conversation and history. Each source module keeps authority over its own mutations. |

## Files and routes

- [Migration 055](supabase/migrations/202612180055_vendor_support_workspace.sql) updates the existing support tickets and messages. New tables hold attachment metadata and per-user read receipts only. Commands reuse the existing idempotency table, audit log and in-app inboxes.
- [Admin route wiring](src/App.tsx), [queue and new ticket](src/pages/admin/vendors/VendorSupport.tsx), [conversation and status controls](src/pages/admin/vendors/VendorSupportThread.tsx), [upload orchestration](src/pages/admin/vendors/supportFiles.ts), [service and record links](src/services/vendorSupport.ts), [database types](src/types/database.types.ts), and [Admin styles](src/styles/admin.css). The retired Admin form and service helpers were removed from [VendorOperationalDetail.tsx](src/pages/admin/vendors/VendorOperationalDetail.tsx) and [vendorAdmin.ts](src/services/vendorAdmin.ts).
- [Private attachment Edge Function](supabase/functions/vendor-support-attachment) and [local Supabase configuration](supabase/config.toml).
- [SQL fixture](supabase/tests/vendor_support_workspace.test.sql), [browser fixture](e2e/vendor-support.spec.ts), [file validation unit tests](src/pages/admin/vendors/supportFiles.test.ts), and [signer request tests](supabase/functions/vendor-support-attachment/request_test.ts).
- Admin paths are `/admin/vendors/support`, `/admin/vendors/support/new` and `/admin/vendors/support/:ticketId`. The [Vendor contract](FACTORY1800_PHASE7_VENDOR_CONTRACT.md) specifies all RPCs, storage requirements and the equivalent Seller paths.

## Local verification

| Check | Result |
| --- | --- |
| Production build and lint | Passed. The build emitted the existing Vite bundle-size advisory. |
| Unit | 32 tests passed across 12 files. |
| Browser | 33 Chromium fixture tests passed. The two new cases exercised creation with attachment upload, mobile conversation, read tracking, image preview, download, Admin reply and resolution. |
| PostgreSQL | 13 support lifecycle checks, two concurrent-operation checks, and 156 earlier-phase regression checks passed. |
| Edge handler | Four request fixtures passed using Node’s test runner and a `Deno.test` adapter. The tests cover scoped signing, denial, expiry response, forced PDF downloads and generic failures. |
| Formatting | `git diff --check` passed. |

The browser tests intercept Auth, RPC and Storage. The SQL tests exercise a disposable PostgreSQL model, with original Studio schema migrations 030–032 included for support record dependencies. The two-session fixture holds a resolution transaction open and proves the competing reply fails on stale revision, leaving one resolution notice and no extra message. Normal SQL fixtures roll back. Run the optional support race with `psql -X -v ON_ERROR_STOP=1 -v support_race=1 -f supabase/tests/vendor_support_workspace.test.sql` on a dedicated disposable Unix-socket database.

## Legacy compatibility and staging gates

Migration 055 follows 054. It relies on the existing support baseline, migration 024, the inbox and private Storage patterns, and prior vendor operational modules for related records. The old Admin thread signature is a scoped pagination adapter. Seller clients need to switch direct table access and the retired Admin write operation to the shared RPCs. Legacy support records are retained. The conversation projection provides up to 30 messages per page and the latest 100 audit events. External communications and internal notes are outside the implemented support workflow.

The hosted database, production Storage and the Windows repo were outside this local implementation. Shared staging still needs canonical Seller users and RLS, migration history reconciliation through 054 from the prior reports, migration 055, and an approved deployment of the new attachment signer in that environment. Test actual uploads and expire signed links with Admin, approved Vendor, non-approved Vendor and another tenant. Verify both notification destinations and related record links in the Windows frontend. The [Vendor handover checklist](FACTORY1800_PHASE7_VENDOR_CONTRACT.md) includes the authorized cleanup procedure for unregistered uploads.

The updated [Vendor Support workspace](http://192.168.1.38:5173/admin/vendors/support) runs on the current LAN address, port 5173. It requires migration 055 on the selected backend for real conversations and the new signer for real attachment downloads.

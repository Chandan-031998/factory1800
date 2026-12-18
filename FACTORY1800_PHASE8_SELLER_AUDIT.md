# Phase 8B Seller Central functional audit

Audit scope: current Windows working tree, 18 December 2026. Evidence is source, local tests and build only; no tenant data, migration, RLS, Storage or deployment was changed.

## Active route/guard evidence

`src/App.tsx` has authenticated account routes for onboarding, documents, notifications and Phase 7 support. Catalogue, operations, finance and insights routes are nested in `OperationalRoute`, which redirects non-approved users to onboarding. This correctly leaves Support outside the approved-only guard. Support uses RPC-only Phase 7 services; the obsolete direct support table path remains only in `EngagementPages.tsx`, but `/support` no longer routes there.

| Area | Live route(s) | Actual action / contract | Audit result |
|---|---|---|---|
| Dataset/catalogue | `/products`, `/assigned-products`, `/inventory` | dataset media/service, assignment RPCs, reasoned stock adjustment | Implemented locally; private media bucket/configuration and shared schema need staging. |
| Orders/shipping/returns | `/orders/:id`, `/shipping`, `/returns` | scoped order reads; `catalog_vendor_status_change`, message and return-response RPCs | Individual/multi-line order projection is present; direct table reads remain dependent on RLS. |
| Commercial/Studio | `/commercial-quotations`, `/custom`, `/quotes`, `/custom-orders` | commercial RPCs; Studio portal plus older direct readers | Commercial workflow locally connected; Studio route alias does not prove request focusing. |
| Category/onboarding/documents | `/category-requests`, `/documents`, `/onboarding` | Phase 4 RPC services | Routes connected; full shared-workflow acceptance still migration-052 dependent. |
| Finance | `/settlements`, `/invoices`, `/transactions` | Phase 5/6 RPCs and legacy table readers | Paise handling and scoped routes implemented; 053/054 Storage and actual payment verification are pending. |
| Support | `/support`, `/support/new`, `/support/:ticketId` | Phase 7 config/list/detail/command/read RPCs | Ticket/create/reply/reopen, upload, signer UI, cursor pagination and refresh are connected locally; related-record selection and safe record focus are incomplete. |

## Material findings

1. **P0 staging blocker:** Admin readiness dependencies 048–055 and private buckets/functions are not locally proven.
2. **P1 support:** ticket creation lacks an authorized related-record picker; `/custom-requests` is an alias, not evidence of request focusing; returns query focus is unverified.
3. **P1 sensitive surface:** active older modules directly query RLS-protected tables (`vendor_orders`, shipments, returns, transactions, onboarding relations). Frontend source does not establish backend authorization; verify RLS in isolated staging.
4. **P1 onboarding:** legacy onboarding services still write bank/onboarding tables directly while Phase 4 status/submit RPCs coexist. Reconcile against 052 before release.
5. **P2:** support refresh has local merge evidence only; no browser fixture validates timer, visibility or stale response behavior.

## Validation

The last local run before this audit: build passed; lint had zero errors and four pre-existing warnings; Vitest passed 16 files / 45 tests. Tests are mostly helper and route-registration tests, not full workflow/browser acceptance.

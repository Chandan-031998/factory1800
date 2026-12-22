# Factory1800 Logistics Partner Portal LP5A readiness report

The local portal is prepared for staging acceptance. Fresh-stack staging requires the canonical Seller baseline. Release readiness also depends on target migration ledger reconciliation, real Supabase Auth and Storage verification, and hosting and operational approval. LP5A preserved migrations 001–107.

## Corrections and checks

- Preserved known protected destinations through sign-in so shipment, settlement and notification links reopen their requested record. Added email callback failure feedback and removed an unrouted Support placeholder.
- Added an Apache-ready production artifact with SPA refresh routing, the portal HTTPS redirect, noindex headers, no-store HTML and caching for fingerprinted assets. The production build rejects a plain HTTP Supabase origin and keys without the browser publishable prefix.
- Both repositories passed lint, TypeScript and production compilation with fixture configuration. Admin and storefront passed 37 unit tests and 119 mocked Chromium tests. Twelve credentialed tests were skipped. The portal passed five unit tests and ten mocked Chromium tests. The offline storefront SEO audit checked 47 routes.
- Apache 2.4.67 served all 19 direct portal routes on loopback, including protected paths and Auth callbacks. The fixture passed query-preserving canonical and HTTPS redirects, genuine 404s, noindex and cache headers, blocked access to the hosting file, and gzip with the optional modules loaded. Production TLS and hosting were not contacted. The build also rejected synthetic secret-key and plain-HTTP inputs.
- Replayed all 107 migrations on a disposable PostgreSQL instance with synthetic Auth, Storage and Seller prerequisites. The combined logistics suite passed 184 reported assertions. Independent LP1 and core order, fulfilment and storefront regressions passed. The fresh local baseline reported the logistics switch off, zero partner enrollments, Cashfree off and storefront COD off. Test enablement was confined to the disposable fixtures.

## Cross-application workflow

1. Admin approves an application or issues an email-bound invitation. The partner verifies email and satisfies MFA. The operational gate and partner enrollment control access separately.
2. Admin assigns an eligible packed parcel. The partner accepts and coordinates pickup. Warehouse staff verify physical handover through the existing transition that commits inventory exactly once. The Factory1800 shipment reference remains attached to the same parcel.
3. The partner records transit milestones and submits proof. Staff verify proof and record delivery through the canonical per-parcel transition. Buyer Order Details and Track Order read the owner-scoped projection. Private evidence, notes and partner charges stay outside buyer tracking.
4. Staff review exceptions and can authorize another attempt or return to origin. Approved reverse pickups reuse the customer return. Warehouse receipt and inspection govern disposition. Partner operations leave refunds and stock restoration to their existing roles.
5. Finance allocates eligible forward and reverse lines to the existing settlement, approves the statement and records partial or final payments. An enrolled partner sees the scoped ledger projection, masked references and in-app notifications. No separate accounting ledger is introduced.

## Security review

Operational RPCs derive the partner from the authenticated account, verified email, approved active membership, current enrollment and AAL2. The database fixtures covered cross-partner denial, stale assignments, suspension, read-only finance, notification ownership and redacted history. Current assignment checks govern operational writes and partner evidence. Private signed previews require scoped access when issued. The replayed database showed all three logistics buckets as private, protected finance and notification tables without direct authenticated read access, and partner mutation RPCs without anonymous execution grants. Testing actual Storage transfer and signed URL expiry is scheduled for LP5B.

## Performance and release constraints

The production build still warns about the shared entry chunks. The measured portal entry was approximately 532 kB minified and 153 kB gzip. Admin and storefront's shared entry was approximately 616 kB minified and 181 kB gzip. The portal build also emitted React Router module-directive notices. Review route-level splitting and reporting workloads after staging measurements. Results here do not measure real mobile latency or large ledger exports.

Hosted Supabase, DNS, certificates, SMTP, credentialed workflows and real payments were outside LP5A. The final configuration preserves the default-off operational gate. Cashfree configuration, Vendor activation and new COD remain separate rollout decisions.

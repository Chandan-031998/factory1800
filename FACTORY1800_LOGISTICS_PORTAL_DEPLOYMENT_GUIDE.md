# Factory1800 Logistics Partner Portal deployment guide

This is the release sequence for a separately approved deployment. LP5A prepared the local artifact and procedures. The target origin is `https://logistics.shopfactory1800.com` and the backend migration boundary is 107.

## 1. Establish the target and recovery points

1. Confirm the approved environment, Supabase project reference, migration ledger, Auth settings, active Edge revisions and portal document root. Record the currently served Admin, storefront and portal artifact versions.
2. Take and verify a database recovery point. Back up private Storage object contents and metadata or verify the provider's separate object recovery procedure. Supabase database backups do not restore deleted Storage objects. Record how to restore Auth configuration and document rotation procedures without exporting secrets into the release artifact. [Supabase database backups](https://supabase.com/docs/guides/platform/backups)
3. For a fresh project, initialise compatible Supabase Auth and Storage, apply 001–022, install the canonical, versioned Seller Central baseline, and run the read-only Seller preflight before 023. The SQL model used for local regressions is a fixture. It cannot substitute for the canonical Seller schema, triggers, grants and policies. Compare existing metadata and migration versions on an established environment before proceeding. [Seller preflight](supabase/staging/check_seller_baseline.sql) · [Isolated staging setup](FACTORY1800_STAGING_SETUP.md)

## 2. Install and verify the compatible backend

1. Review the exact pending migration list and preview the change in an approved isolated environment. Apply original migrations 001–107 in version order from the target's verified boundary, including the Seller prerequisite on a fresh installation. LP1–LP4 use 104 for membership and invitations, 105 for assignments, 106 for delivery and returns, and 107 for reporting and finance projections.
2. Verify the ledger, RPC signatures, effective grants, Storage policies and RLS before changing the frontend. Keep the LP2 global switch disabled and partner enrollment empty. Keep Cashfree, Vendor activation and new COD in their approved disabled configuration.
3. Verify the two exact Auth redirects on the target and the approved SMTP settings. Retain the existing Admin and storefront Auth origins. Check the [configuration checklist](FACTORY1800_LOGISTICS_PORTAL_CONFIGURATION_CHECKLIST.md) and [LP5B acceptance checklist](FACTORY1800_LOGISTICS_PORTAL_LP5B_STAGING_CHECKLIST.md).
4. Make the compatible Admin and customer artifacts available after the backend. Verify Admin approval and confirmation paths and existing customer tracking. Serve the portal artifact only after those checks pass.

## 3. Build and serve the portal artifact

Use Node 24 with the locked dependencies. From `/Users/chandangirish/Documents/factory1800-logistics`, run `npm ci`, `npm run lint`, `npm run typecheck`, `npm run test:unit` and `npm run build`. The production build requires the target HTTPS API origin and a browser publishable key. Vite embeds those two public configuration values when it builds.

- Publish only the contents of `dist/` to the distinct portal document root. Include the generated `dist/.htaccess` copied from `public/.htaccess`. Keep the portal at the origin root.
- Provision the DNS mapping and a valid certificate for the portal hostname. Use an Apache 2.4 virtual host with `mod_rewrite`, `mod_headers`, `mod_dir`, `mod_mime` and authorization enabled. Permit `AllowOverride FileInfo Indexes AuthConfig Options=Indexes,MultiViews` for the portal root, or install equivalent directives in the virtual host. The routing rules require an effective `FollowSymLinks` or `SymLinksIfOwnerMatch` setting. Compression uses the existing `mod_deflate` and `mod_filter` convention when both modules are loaded. [Apache override rules](https://httpd.apache.org/docs/2.4/mod/core.html#allowoverride) · [Apache rewriting](https://httpd.apache.org/docs/2.4/mod/mod_rewrite.html)
- The shipped HTTP-to-HTTPS rule redirects only the portal hostname. If TLS terminates upstream, have the trusted hosting configuration handle the redirect or expose the trusted HTTPS state to Apache. Verify the public redirect chain to rule out a loop.
- Serve SPA HTML at known portal routes and preserve callback and recovery query strings. Return HTTP 404 for missing assets and unknown URLs. Auth and RPC permissions protect data independently of rewrite rules. HTML is served with `no-store`. Fingerprinted JavaScript and CSS use immutable caching.
- Keep the HTML `noindex, nofollow` and the portal-wide `X-Robots-Tag` header. Exclude the portal from public sitemaps. Crawlers must be able to see the noindex directive if they discover the shell. Keep callback and invitation query parameters out of retained Apache or proxy access logs. [Google indexing directives](https://developers.google.com/search/docs/crawling-indexing/robots-meta-tag)

## 4. Rollback and operational release

Keep a previous compatible static artifact and its hashed assets available when switching releases. For a frontend failure, restore the previous compatible artifact or take the portal offline. Keep the enrollment switch disabled and preserve the shared ledger and evidence. For a database defect, stop affected writes, prefer a reviewed forward correction, and reconcile shipment, inventory, and financial activity before any separately authorized restore. Rehearse restoration of the database and private objects together. Do not reverse individual migration files on a live project.

A served portal remains gated until LP5B validates the real Auth, Storage and cross-application behavior in isolation and release owners approve operational enrollment.

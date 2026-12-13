# FACT18 Deployment

## Required environment

```dotenv
VITE_SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co
VITE_SUPABASE_PUBLISHABLE_KEY=YOUR_BROWSER_SAFE_KEY
VITE_SITE_URL=https://YOUR_PRODUCTION_DOMAIN
```

Set `APP_URL` as a Supabase Edge Function secret. Never expose `SUPABASE_SERVICE_ROLE_KEY` to Vite or the browser.

## Release procedure

1. Use a staging or isolated Supabase project for destructive and credentialed tests.
2. Review migration history with `npx supabase migration list --remote`.
3. Dry-run with `npx supabase db push --dry-run --remote`, then apply reviewed migrations.
4. Deploy `create-order`, `generate-invoice`, and `admin-staff`.
5. Run `npm ci`, `npm run typecheck`, `npm run lint`, `npm run test:unit`, `npm run test:e2e:public`, and `npm run build`.
6. Build with `SEO_REPORT_PATH=seo-audit.json npm run build`, then run `npm run seo:check`. The build includes raw public pages, Apache rewrites, robots directives and all sitemap files.
7. Verify the artifact on Apache staging. Deploy the full `dist/` directory on release, including `.htaccess`, `__pages/`, and `__errors/`.
8. Smoke-test Auth redirects, public catalogue reads, private routes, Edge Functions, Storage signed URLs, and order creation.

## Rendering and caching

Public routes have build-time HTML generated from the browser-safe Supabase catalogue. The React app replaces each initial page when its route data is ready. Apache serves real 404 responses for missing routes, retains the required private app fallbacks, and redirects old URLs. Enable `mod_rewrite`, `mod_headers`, `mod_mime`, and the equivalent of `AllowOverride All` for the artifact root. Enable `mod_deflate` or equivalent compression where available. The hosting template is `hosting/production.htaccess`.

Use Node 24 for the build. A production artifact requires `VITE_SUPABASE_URL` and its publishable or legacy anon key. `SEO_OFFLINE=1` builds the static routes for local work without catalogue products. The canonical production origin is `https://shopfactory1800.com`.

After product, inventory, price, category, policy or SEO changes, regenerate the entire artifact with the current public data. The scheduled SEO workflow builds a fresh artifact once per hour and can also run manually or on the `storefront-catalog-changed` repository dispatch event. Configure the Supabase URL repository variable and the browser-safe publishable key secret before enabling it. The workflow publishes a build artifact for review. Release the artifact through the existing hosting workflow. A static catalogue reflects the last release until the next release. React continues to check current stock and prices.

For a standalone check on Apache staging, set `SEO_TEST_ORIGIN` to the staging origin and run `npm run seo:check` with the matching `seo-audit.json`. Enable the SEO Management panel by applying `202612130038_storefront_seo.sql` after the business identity migrations.

## Backup and recovery

- Enable Supabase point-in-time recovery appropriate to the production plan.
- Schedule database backups and periodically test restoration into a separate project.
- Export and version migration history; do not treat `seed.sql` as a backup.
- Replicate private invoices and return attachments according to the approved retention policy.
- Document RPO/RTO, recovery owners, DNS rollback, and Edge Function rollback.

## External integrations

Razorpay and Shiprocket adapters fail closed. Do not expose online payment or automated shipping until credentials, server-side signature/webhook verification, idempotency, reconciliation, and provider-specific failure tests are complete. Email/SMS claims must also remain disabled until a provider is configured and delivery is verified.

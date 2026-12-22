# FACT18 Deployment

## Required environment

```dotenv
VITE_SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co
VITE_SUPABASE_PUBLISHABLE_KEY=YOUR_BROWSER_SAFE_KEY
VITE_SITE_URL=https://YOUR_PRODUCTION_DOMAIN
```

Set `APP_URL` as a Supabase Edge Function secret. Never expose `SUPABASE_SERVICE_ROLE_KEY` to Vite or the browser.

## Release procedure

1. Use a dedicated isolated project approved for staging. Confirm the project reference, migration ledger, backup and recovery owner.
2. Review the historical Seller prerequisite and migrations 001–097. Inspect with `npx supabase migration list --remote` and preview with `npx supabase db push --dry-run --remote`. The commands shown use the current CLI syntax.
3. Apply the reviewed migrations and deploy `create-order`, `generate-invoice`, `admin-staff`, `cashfree-checkout` and `cashfree-webhook` for that target. Keep the Vendor and Studio environments on their approved configuration.
4. Run lint, TypeScript checks, unit tests, the SQL acceptance suites and the local fixture browser suite. Check the production artifact with offline SEO, then rebuild using the staging catalogue for Apache validation.
5. Verify the entire artifact on Apache, including `.htaccess`, `__pages/` and `__errors/`. Check public catalogue data, Auth redirects, private routes and signed downloads. Use the [staging acceptance plan](FACTORY1800_PHASE5B_STAGING_ACCEPTANCE_PLAN.md) for payment, delivery and release gates.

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

Keep new storefront COD disabled. Cashfree stays gated until approved sandbox acceptance and financial sign-off. Use the [Cashfree configuration guide](FACTORY1800_CASHFREE_CONFIGURATION_GUIDE.md) and the [local delivery partner contract](FACTORY1800_LOCAL_DELIVERY_PARTNER_CONTRACT.md). Email and SMS require separate provider configuration and verification.

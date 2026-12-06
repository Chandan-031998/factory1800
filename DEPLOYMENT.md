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
6. Generate the production sitemap after the build with `SITE_URL=https://YOUR_PRODUCTION_DOMAIN npm run sitemap`.
7. Add `Sitemap: https://YOUR_PRODUCTION_DOMAIN/sitemap.xml` to the deployed `robots.txt`.
8. Deploy `dist/` with SPA fallback routing to `index.html`.
9. Smoke-test Auth redirects, public catalogue reads, private routes, Edge Functions, Storage signed URLs, and order creation.

## Rendering and caching

The application currently uses client-side rendering with route-level code splitting and TanStack Query caching. Runtime canonical, robots, Open Graph, Organization, Product, and Breadcrumb metadata is implemented. Public prerendering/SSR is not yet implemented and remains an SEO launch consideration for product discovery.

## Backup and recovery

- Enable Supabase point-in-time recovery appropriate to the production plan.
- Schedule database backups and periodically test restoration into a separate project.
- Export and version migration history; do not treat `seed.sql` as a backup.
- Replicate private invoices and return attachments according to the approved retention policy.
- Document RPO/RTO, recovery owners, DNS rollback, and Edge Function rollback.

## External integrations

Razorpay and Shiprocket adapters fail closed. Do not expose online payment or automated shipping until credentials, server-side signature/webhook verification, idempotency, reconciliation, and provider-specific failure tests are complete. Email/SMS claims must also remain disabled until a provider is configured and delivery is verified.

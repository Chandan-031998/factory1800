# FACT18 Storefront

A customer-facing React + TypeScript storefront for FACT18, backed by Supabase Auth and PostgreSQL.

## Included

- Editorial responsive homepage based on the approved “Drape Choreography” direction
- Live published products across sarees, blouses, jewellery, accessories and essentials
- Server-side catalogue filters, search, sorting, pagination and quick view
- Product detail galleries, colour/size/quantity selection, zoom, wishlist and recently viewed state
- Guest local cart/wishlist with authenticated Supabase merge and persistence
- Signature Complete the Look builder with dynamic selection and combined price
- Search overlay and dedicated search results
- Server-validated COD checkout, inventory reservation, coupons, shipping, tax, order tracking, returns and private invoices
- Supabase registration, email verification, login, recovery, protected customer account and role-verified admin access
- About, contact, FAQ, policy, tracking, care, size-guide and 404 pages
- Route-based lazy loading, responsive layouts, reduced-motion support and page metadata

## Local development

```bash
npm install
npm run dev
```

Open [http://localhost:5173](http://localhost:5173).

## Validation

```bash
npm run typecheck
npm run lint
npm run test:unit
npm run test:e2e:public
npm run build
npm run preview
```

Credentialed and mutating browser tests are disabled by default. Run them only against an isolated Supabase project; see [TEST_REPORT.md](./TEST_REPORT.md).

## Backend foundation

Phase 1 provides the version-controlled Supabase PostgreSQL, Auth, Storage, RLS and Edge Function foundation. Phase 2 connects authentication, account data, shopping state and the published catalogue. Phase 3 provides role-verified administration. Phase 4 adds trusted checkout and fulfilment workflows. Phase 5 adds privilege-escalation protection, sensitive-operation rate limits, automated browser/accessibility checks and production deployment guidance.

Operational documentation: [Supabase setup](./SUPABASE_SETUP.md), [administrator setup](./ADMIN_SETUP.md), [deployment](./DEPLOYMENT.md), [security](./SECURITY.md), and the [verified test report](./TEST_REPORT.md).

Cash on Delivery is implemented but remains disabled until an administrator sets `cod_eligible` to `true`. Razorpay and Shiprocket adapters intentionally fail closed until credentials and verified server-side integrations are supplied.

## Generated assets

Project photography under `public/images/` was generated specifically for this FACT18 demonstration using the built-in image generation workflow. The final prompts specified premium Indian saree campaign photography, the approved burgundy/ivory/antique-gold palette, adult models, authentic textile detail, and no text, logos, watermarks or public-figure resemblance.

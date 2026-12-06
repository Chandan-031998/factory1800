# FACT18 Phase 5 Verification Report

Date: 6 December 2026 (Asia/Kolkata)

## Verified results

| Area | Result |
|---|---|
| Dependencies | `npm install` completed; 0 reported vulnerabilities |
| TypeScript | Passed |
| ESLint | Passed with 0 warnings |
| Unit tests | 3 passed |
| Public Playwright | 11 passed: all public/protected route matrix, live search/filter/sort, variant selection, guest wishlist/cart persistence, Complete the Look, unauthorised admin matrix, SEO directives, and 320/768/1440 overflow checks |
| Accessibility | 3 axe pages passed with 0 serious/critical violations after contrast and ARIA fixes |
| Production build | Passed; route chunks generated |
| Supabase migrations | 001–018 applied to project `xfrrpvwaenbagwdguxbn` |
| Database lint | No schema errors |
| Anonymous API security | Public product read passed; profiles, orders, user roles, inventory, role mutation, and private invoice listing exposed no private data; role mutation returned 42501 |
| Credential scan | Frontend environment contains only `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY`; source scan found service-role references only as server-side environment lookups. This workspace is not a Git worktree, so historical Git commits could not be scanned. |
| Responsive visual check | Homepage rendered at 320, 768 and 1440 px with no horizontal overflow |
| Lighthouse (local production build) | Performance 87, Accessibility 100, Best Practices 100, SEO 100; FCP 1.5 s, LCP 3.8 s, CLS 0.043, TBT 10 ms |

## Implemented during Phase 5

- Fixed Admin-to-Super-Admin privilege escalation and audited RBAC writes.
- Added authenticated sensitive-operation rate limits and hardened/deployed `admin-staff`.
- Replaced production homepage/filter mock arrays with Supabase catalogue metadata.
- Connected CMS pages, FAQs, newsletters, and contact enquiries to Supabase.
- Added runtime canonical/noindex/Open Graph metadata and accurate Organization/Product/Breadcrumb schema.
- Added robots exclusions and an environment-driven XML sitemap generator.
- Fixed invalid disabled checkout navigation, inactive quick-view controls, closed-overlay focus exposure, Complete the Look layout selectors, contrast, and prohibited ARIA usage.

## Not verified / not run

Credentialed and mutation scenarios 1, 2, and 8–20 are scaffolded and gated behind `E2E_ENVIRONMENT=isolated` and `E2E_ALLOW_MUTATIONS=true`. They were not run because no isolated test Supabase project and dedicated customer/admin accounts were supplied. Several currently verify only the authenticated workflow entry point and still need deterministic fixture setup plus database outcome assertions. Registration email delivery, recovery email delivery, MFA/AAL2, customer-to-customer isolation with two real JWTs, admin CRUD mutations, duplicate COD submission, and concurrent stock contention therefore remain unverified end-to-end.

The repository pgTAP suite was not executed because the local Supabase Docker stack was not running. Remote schema lint and direct anonymous REST/Storage probes passed, but those do not replace the isolated database integration suite.

## Remaining defects and launch blockers

1. Production Supabase currently contains 55 demonstration products and generated/local demonstration imagery. Replace or explicitly approve them.
2. Full admin CRUD is incomplete for variants, categories, collections, bundle items, banners/uploads, and portions of CMS content; the isolated mutation test scaffolds require full outcome assertions.
3. COD remains disabled until approved business, GST, tax, shipping, returns, and invoice settings are configured.
4. Razorpay, Shiprocket, SMTP/email delivery, and SMS are not configured.
5. Auth dashboard settings, MFA enforcement, backups/PITR, monitoring, and recovery procedures require operational verification.
6. Legal policies and official business/contact details are not approved/published.
7. Public forms need abuse protection beyond database constraints.
8. LCP is 3.8 s and the shared entry chunk is about 717 KB minified; local JPEG/PNG assets, especially the 456 KB logo, need responsive modern-format optimization.
9. Public SSR/prerendering is not implemented; the sitemap needs the final HTTPS domain at deployment.
10. The production domain is not configured in the repository and the Supabase secret-name audit confirms `APP_URL` is currently absent. The deployed `admin-staff` function now fails closed with 503 until this secret is configured and the function is redeployed.

## Production readiness

FACT18 is **not production-ready**. The verified public storefront and database controls are materially improved, but the unexecuted authenticated mutation suite, incomplete admin CRUD, demonstration production data, missing legal/business configuration, external providers, MFA/operations checks, and performance work are launch blockers.

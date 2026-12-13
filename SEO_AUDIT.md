# Factory1800 technical SEO audit

Audit run 13 December 2026 for [shopfactory1800.com](https://shopfactory1800.com/). The implementation is in the local workspace and the production site was audited with read-only requests.

## Observed production baseline

| URL | HTTP status | Initial result |
| --- | --- | --- |
| `/` | 200 | A 1,004-byte React shell with the old title and an empty root. |
| `/sarees` | 200 | Same shell size and title as the homepage. |
| `/seo-audit-missing-route` | 200 | Same shell, creating a soft 404. |
| `/sitemap.xml` | 200 | The HTML shell was served for the sitemap URL. |
| `/robots.txt` | 200 | Text file with crawler blocks for paths whose noindex directives need to remain accessible. |

## Implementation

- The homepage ships the requested title, description, canonical, site name and a visible H1. The shared metadata builder sets route-level Open Graph, Twitter Card and robots tags. It connects the storefront and its brand to the legal operator and the preferred WebSite identity. The Instagram URL is the one supplied for Factory1800. [Google site-name documentation](https://developers.google.com/search/docs/appearance/site-names), [Schema.org OnlineStore](https://schema.org/OnlineStore)
- The build reads the **public Supabase catalogue** with the browser-safe key. It creates initial HTML for the homepage, categories, public information and Custom Studio pages, and every published product returned by the catalogue. React mounts the existing storefront and replaces the initial content when the matching route is ready. The existing app uses client-side mounting. The generated HTML provides a progressive handoff to the app.
- Initial product pages contain crawlable links, real catalogue imagery, descriptions, SKU, price, availability and connected Product and Offer markup. Published category links and accessible breadcrumbs connect the catalogue. The schema leaves out properties whose values cannot be verified or are absent from the customer-facing content, including reviews, ratings, product condition and unapproved shipping or return terms.
- Apache serves static route snapshots, publishes a sitemap index plus pages, categories, products and images sitemaps, and returns HTTP 404 for missing routes. The canonical host rules cover HTTP on the production host and the configured www hostname. Configured legacy URLs and trailing-slash and index-file variations redirect permanently. Account and admin pages retain their existing auth guards and ship with crawlable noindex directives. Unapproved policies and empty FAQ content stay outside the sitemap. [Google sitemap index documentation](https://developers.google.com/search/docs/crawling-indexing/sitemaps/large-sitemaps), [Apache rewrite documentation](https://httpd.apache.org/docs/current/en/rewrite/htaccess.html)
- The public assets include a gold lotus favicon on burgundy with ICO, PNG, Apple and Android sizes, a manifest, and a 1200 × 630 share image. Existing local hero and product photos use responsive AVIF and WebP with a JPEG fallback. The existing typefaces are served as local WOFF2 with their licences, the first hero is discoverable in the initial response, and admin and search UI load on demand. [Google favicon documentation](https://developers.google.com/search/docs/appearance/favicon-in-search)
- **Admin → Settings → SEO Management** provides metadata and social and favicon management, search previews, route exclusions, redirect editing and build-time audit status. Product metadata, slugs and alt text remain in the product editor. The additive `202612130038_storefront_seo.sql` migration restricts edits to existing MFA-verified administrators and supplies public product modification dates without exposing inventory quantities.

## Verified local production artifact

| Check | Result |
| --- | --- |
| Public URLs | 89 |
| Public routes with initial HTML | 89 |
| Indexable URLs | 78 |
| Published product URLs | 59 |
| Raw Apache HTTP routes checked | 106, including noindex routes and a real 404 |
| Rendered Chromium public routes | 89 of 89 using the published catalogue snapshot |
| Browser guest/noindex checks | 11, including account, checkout, seller and admin access |
| Missing indexable titles or descriptions | 0 |
| Duplicate indexable titles or descriptions | 0 |
| Canonical or initial heading errors | 0 |
| Local structured data assertion errors | 0 |
| Broken internal links and missing local page images | 0 in the generated-route crawl |
| Public Supabase product images | All 16 distinct remote image URLs returned an image response |
| Product image alt fields missing | 0 in the published catalogue read |
| Build and unit tests | Build, TypeScript and lint passed, along with all 13 unit tests |
| Settings and timestamps migration | Applied to an isolated PostgreSQL fixture. MFA, read/write boundaries, redirect validation and public catalogue timestamps passed. |

The browser audit checked mobile rendering at 390 px and selected storefront pages at 1440 px. Catalogue fixtures used actual public product data. The build preserves the existing account and admin routes. Live signed-in checkout and vendor transactions were outside this read-only SEO audit.

## Performance

Mobile Lighthouse ran against the local Apache production artifact using simulated throttling and the live public API. These are lab measurements.

| Metric | Initial SEO build | Final build |
| --- | --- | --- |
| Lighthouse SEO | 100 | 100 |
| Lighthouse performance | 75 | 80 |
| Simulated LCP | 5.0 s | 4.6 s |
| Observed trace LCP | 1.12 s | 0.43 s |
| CLS | 0.0001 | 0.000 |
| Total blocking time | 1 ms | 9 ms |
| Speed Index | 6.5 s | 5.2 s |

The final simulated LCP exceeds 2.5 seconds. Field LCP, CLS and INP remain unverified. Lighthouse’s total blocking time is a lab metric. The 640 px hero AVIF is about 13 KiB, and the 1,280 px AVIF is about 45 KiB, compared with the original 384 KiB JPEG. The largest generated main JavaScript chunk remains above Vite’s size-warning threshold at approximately 736 kB before compression.

## Release checks and remaining actions

1. Apply the reviewed SEO migration in staging after the business identity migrations. Verify the standalone Apache configuration, real 301 and 404 responses, and publication of `.htaccess` and all generated files. The lastmod enhancement for inventory and variants takes effect after migration. This build falls back to existing catalogue timestamps when that RPC is unavailable.
2. Configure the artifact workflow with the public Supabase URL and publishable key. The scheduled or dispatch-triggered workflow creates updated artifacts. Publish refreshed artifacts through the existing hosting release process when the catalogue changes. Static HTML and the sitemap reflect the last published artifact, while the app checks live catalogue values.
3. Supply verified business contact and address details in Business & Legal Information. Publish approved policies and FAQ content when ready. Set up Search Console ownership for the canonical domain, then submit the sitemap and inspect representative URLs and rich results after deployment. Track field LCP, CLS and INP once enough traffic is available.

The build and audit did not deploy changes to production. Google indexing, rankings, sitelinks and field metrics require Search Console or real-user evidence.

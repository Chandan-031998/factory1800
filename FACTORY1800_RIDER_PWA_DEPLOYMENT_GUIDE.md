# Factory1800 rider PWA deployment guide

This guide is a handoff for a later authorized deployment. The current deliverable is local.

## Build and local verification

1. Work in the `factory1800-logistics` repository. Use the repository's Node version and install the locked dependencies with `npm ci`.
2. Give the environment the intended Supabase HTTPS origin as `VITE_SUPABASE_URL` and the browser publishable key as `VITE_SUPABASE_PUBLISHABLE_KEY`. The browser build contains those public values. Keep privileged credentials in the backend. [Supabase API keys](https://supabase.com/docs/guides/getting-started/api-keys)
3. Run `npm run lint`, `npm run test:unit`, `npm run test:e2e` and `npm run test:pwa`. The last command builds and serves a production bundle on loopback with a fixture API origin.
4. Run `npm run build` again with the environment-specific public settings when preparing the approved release artifact. Check `dist/index.html`, `dist/manifest.webmanifest`, `dist/sw.js`, `dist/pwa/`, the content-hashed assets and hidden `dist/.htaccess`.

## Hosting and installation

- The target remains `https://logistics.shopfactory1800.com`. Serve the complete build from a dedicated HTTPS document root. Preserve the exact SPA and Auth callback fallbacks. Missing assets should return 404. Serve the manifest as JSON and the root worker as JavaScript. [MDN installability guidance](https://developer.mozilla.org/en-US/docs/Web/Progressive_web_apps/Guides/Making_PWAs_installable)
- Use the portal Apache rules. Give `sw.js` and the manifest revalidation headers, operational HTML `no-store`, and hashed JS/CSS immutable caching. The separately authored public offline page must be cacheable. If a CDN is used, verify its effective headers and publish a complete release together.
- A release worker waits for older portal windows to close before it takes over. It removes older caches under its own prefix after activation. Keep the deployment artifact intact for rollback, including the matching worker, manifest, and assets.
- In Supabase Auth, confirm the exact allowed redirect URLs `https://logistics.shopfactory1800.com/auth/callback` and `https://logistics.shopfactory1800.com/reset-password`. Keep the existing storefront site settings and sign-in flow. Test confirmation and recovery with the original browser in hosted acceptance. [Supabase redirect URLs](https://supabase.com/docs/guides/auth/redirect-urls)
- In Chromium use the available install action or browser menu. In iPhone and iPad Safari use Share, then Add to Home Screen. The included Apple startup images target 375×667 at 2×, 390×844 at 3×, 430×932 at 3×, and 768×1024 at 2× in portrait. Other Apple sizes fall back to the browser's default launch behavior. [Apple startup images for PWAs](https://web.dev/learn/pwa/enhancements#splash-screens)

## Hosted acceptance

Verify installation on physical Android and iOS devices after HTTPS hosting is approved. Open a protected route signed out, sign in, view an authorized test job, lose connectivity, restore connectivity, confirm its current status, sign out, and reopen the same route. Inspect browser Cache Storage for the app cache and confirm it contains only the public offline assets and exact build JS/CSS. Hosted test data, external riders and provider configuration require their own approval.

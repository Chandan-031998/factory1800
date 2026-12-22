# Logistics Partner Portal LP1 test results

| Check | Result | Evidence |
| --- | --- | --- |
| Migration replay | PASS | All 104 versioned migrations replayed on disposable PostgreSQL using synthetic Supabase Auth, Storage and Seller prerequisites. |
| LP1 SQL | PASS | 29 assertions cover verified registration, pending restrictions, review and rejection, invitation email binding and one-use behavior, existing partner reuse, MFA, customer and staff isolation, private documents and registry suspension. |
| Existing SQL suites | PASS | Manual delivery, Phase 2A, Phase 2B, Phase 2C, Cashfree and Vendor security passed on the LP1 schema. |
| Standalone portal | PASS / MOCKED | Five Chromium cases cover the password-reset request and PKCE callback, registration and sign-out, signup confirmation callback, recovery-session enforcement and the approved mobile dashboard. |
| Admin logistics browser | PASS / MOCKED | Six Chromium cases cover existing logistics flows, application review and approval, and invitation link generation. |
| Compilation | PASS | Both applications passed lint, TypeScript and production compilation. Admin offline SEO checked 47 routes with zero issues. The standalone build emits React Router module-level directive warnings. |
| Hosted SMTP and redirect validation | STAGING | Verify delivery to an approved test inbox, sender display, expiry, redirect allowlist, TOTP and actual Storage file transport on an isolated Supabase stack. |

Tests used fixture credentials and mock mail responses. Production Supabase, Cashfree, deployments and live password-reset email remained untouched.

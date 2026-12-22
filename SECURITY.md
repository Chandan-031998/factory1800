# FACT18 Security

## Trust boundaries

The browser is untrusted. Prices, stock, discounts, tax, shipping, order totals, role assignments, payment status, and refund status must be derived or verified by PostgreSQL functions or trusted Edge Functions. Passwords are handled only by Supabase Auth.

## Implemented controls

- RLS on exposed application tables with public catalogue reads and owner-scoped customer data.
- Published/active filters for public products, variants, collections, bundles, banners, and content.
- Only `admin` and `customer` application roles exist; browser clients cannot mutate role assignments or self-promote.
- `SECURITY DEFINER` functions use an empty `search_path` and explicit schema references.
- Atomic, idempotent checkout with advisory locking, current-price recalculation, inventory row locks, snapshots, unique order numbers, and reservation restoration.
- Authenticated rate limits: 10 order creations/hour and 5 return requests/day per actor.
- Private invoice, return-attachment, and avatar storage with signed access.
- Audit logging for catalogue, settings, order, inventory, and RBAC changes.
- Frontend contains only Supabase URL and publishable/anonymous key; no service-role credential was found in the audited source.

## Known gaps

- Public newsletter and contact forms do not have an IP/device rate limiter or CAPTCHA. Add an Edge Function/WAF control before high-traffic production use.
- Supabase Auth platform rate-limit values, SMTP, password policy, breached-password protection, and MFA enforcement require dashboard verification.
- Credentialed cross-customer and staff-role test matrices were not run because isolated test accounts were not supplied.
- Storefront delivery uses AAL2 staff actions and owner-only tracking. Cashfree sandbox acceptance requires separate authorization.
- Review all generated/seed catalogue records and replace demonstration assets before launch.

## Reporting and response

Do not commit secrets or customer exports. Rotate exposed credentials immediately, review Supabase Auth and audit logs, revoke affected sessions, and preserve incident evidence. Define a monitored private security contact before public launch.

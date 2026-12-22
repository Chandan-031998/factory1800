# Factory1800 Logistics Partner Portal configuration checklist

## Browser builds and identities

| Setting | Expected value or behavior |
| --- | --- |
| Portal `VITE_SUPABASE_URL` | HTTPS origin of the existing Factory1800 Supabase API for the chosen environment. Use the same project as the corresponding Admin and customer builds. |
| Portal `VITE_SUPABASE_PUBLISHABLE_KEY` | Browser publishable key with the `sb_publishable_` prefix from that project. The build rejects a missing or differently classified key. Keep service-role, secret, database and provider credentials out of frontend variables and assets. |
| Admin `VITE_LOGISTICS_PORTAL_URL` | Portal origin used in invitation links. Production defaults to `https://logistics.shopfactory1800.com`. Set the isolated portal origin explicitly for staging. |
| Portal session storage | Supabase PKCE using `factory1800-logistics-auth` in the portal origin's browser storage. The one-use invitation is held in tab session storage while sign-in or signup completes. |
| Production origin | `https://logistics.shopfactory1800.com`. The portal runs at the origin root and uses direct browser routes. |
| Roles | Admin reviews applications and issues invitations through the authorized review RPC. Order managers use staff fulfilment and proof controls with MFA. Admin finance approval and payment recording require Admin authorization and MFA. |

Use the environment-specific API and publishable key together. RLS and scoped RPCs protect data behind a public browser key. [Supabase API key classes](https://supabase.com/docs/guides/getting-started/api-keys)

## Auth and email

- [ ] Preserve the project's existing site URL and its Admin and storefront allowlist entries. Add the exact `https://logistics.shopfactory1800.com/auth/callback` and `https://logistics.shopfactory1800.com/reset-password` redirect destinations to the approved project. Use equivalent exact paths on the isolated staging origin. [Supabase redirect configuration](https://supabase.com/docs/guides/auth/redirect-urls)
- [ ] Validate email verification and recovery templates use the caller's allowed redirect and compatible PKCE flow. Test the complete link in the browser where the request originated. The Admin invitation directly opens portal registration and binds acceptance to the intended verified email.
- [ ] Confirm the configured sender `no-reply@shopfactory1800.com`, SMTP delivery, sender domain setup, template handling and delivery controls in LP5B. Provider credentials stay in Supabase configuration. [Supabase custom SMTP](https://supabase.com/docs/guides/auth/auth-smtp)

## Private files

| Bucket | Authorized use |
| --- | --- |
| `logistics-applications` | Applicant verification files in the account's namespace and authorized Admin review. Portal previews request 300-second signed URLs. |
| `logistics-evidence` | Parcel and reverse pickup evidence. Staff and eligible current-assignment uploaders use scoped policies. LP3 previews request 120-second signed URLs. |
| `logistics-partner-documents` | Admin-managed private partner registry documents. Preserve the existing Admin-only policy. |

Verify effective Storage RLS and MIME and size enforcement in the real stack in LP5B. Previously issued signed URLs are bearer links that may work until expiry, even after new previews are denied. [Supabase private asset access](https://supabase.com/docs/guides/storage/serving/downloads)

## Operational gates

- [ ] Keep `core_lp2_settings.enabled` false and `core_lp2_enrolled_partners` empty in the pre-release baseline. A partner needs approved membership, verified email, an active registry record, AAL2 and enrollment for operational access.
- [ ] Keep Cashfree configuration pending, new COD disabled, and Vendor activation outside this release. Keep finance and provider settings separate from the portal build.
- [ ] Confirm approved partner and Admin identities are distinct in staging. Verify suspension, reassignment, account revocation, historical redaction and owner-only storefront tracking.

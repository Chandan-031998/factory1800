# FACTORY1800 Administrator Setup

FACTORY1800 supports exactly two application roles: `admin` and `customer`. Public registration always receives `customer`. Administrator provisioning is a trusted database operation and is not exposed in the browser.

## Bootstrap or verify an administrator

1. Create the intended user through Supabase Auth or the normal registration flow and verify the email address.
2. In the trusted Supabase SQL Editor, confirm the exact email and assign `admin`:

```sql
do $$
declare target_user uuid; target_role uuid;
begin
  select id into strict target_user from auth.users
  where lower(email)=lower('REPLACE_WITH_VERIFIED_ADMIN_EMAIL')
    and email_confirmed_at is not null;
  select id into strict target_role from public.roles where code='admin';
  insert into public.user_roles(user_id,role_id,assigned_by)
  values(target_user,target_role,target_user) on conflict do nothing;
end $$;
```

3. Sign in at `/admin/login`; an authorised session redirects to `/admin/dashboard`.
4. On first production sign-in, choose **Set up authenticator**, scan the QR code in an authenticator app, and enter the current six-digit code. Later sign-ins ask for the current code and verify AAL2 before access is granted.

Never place administrator passwords or service-role keys in source code, localStorage, or a `VITE_*` variable. Do not share administrator accounts.

## Security model

- Migration `202612060020_admin_customer_roles.sql` migrates legitimate legacy full-access assignments to `admin`, removes limited staff roles without promoting them, and leaves customer assignments intact.
- Authenticated clients may read their own role assignment. They cannot insert, update, or delete role assignments.
- New administrator assignments must use a trusted SQL/service-role workflow with an audit trail.
- The obsolete `admin-staff` Edge Function and Staff/Permissions UI are removed.

## Pre-launch checks

- Verify production MFA, SMTP, recovery ownership, password policy, and allowed redirect URLs.
- Confirm product publish/unpublish, image replacement, category images, and inventory changes update the storefront.
- Confirm inventory adjustments require a reason and create audit records.
- Confirm invalid order transitions and anonymous database/storage writes are rejected.
- Configure approved business address, GST number, invoice prefix, tax, returns, shipping, and COD eligibility.

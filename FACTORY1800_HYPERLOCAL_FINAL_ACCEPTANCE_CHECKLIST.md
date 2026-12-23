# Factory1800 hyperlocal · final acceptance checklist

## Local acceptance

- [x] Review migration order through 113 and exercise the final workflow against disposable PostgreSQL with synthetic payment events.
- [x] Confirm the same-day offer, checkout reservation, warehouse inspection, accepted assignment and physically verified handover.
- [x] Check order ownership, stale assignment rejection, OTP access controls, default staff approval, and the original delivery window in tracking.
- [x] Verify inventory commits once, returns retain the existing approval workflow, and an approved rider statement reports the exact partial-payment balance.
- [x] Verify the manifest, worker cache policy, protected route behavior, logout and offline reconnection in a local Chromium build.
- [x] Run Admin, customer and rider regressions with mocked services and verify the production builds.

## Separate approvals pending

- [ ] Confirm hosted Supabase migration parity and pilot feature flags.
- [ ] Verify HTTPS, hosting headers, Auth confirmation and recovery on the target origin.
- [ ] Verify installation, startup behavior, and reconnect on physical Android and iOS devices.
- [ ] Configure and approve Cashfree for the intended environment, independently of the PWA.
- [ ] Configure and approve SmsHorizon or WhatsApp sending in staging, independently of delivery verification.
- [ ] Approve and enroll any external rider in the intended environment.
- [ ] Approve production deployment. Future COD checkout, automatic OTP confirmation and real payouts retain their separate controls.

Local acceptance used isolated data and fixture APIs. Hosted changes and deployment are pending.

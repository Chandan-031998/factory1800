# Factory1800 final launch checklist

Phase 5A provides local acceptance evidence. Production release requires separate approval after staging.

- [x] Replay migrations 001–096 and the forward correction in 097 on disposable PostgreSQL.
- [x] Verify the Phase 2A, 2B, 2C, Cashfree, manual delivery and stock concurrency suites on the final schema.
- [x] Confirm historical COD fulfilment with new storefront COD checkout disabled.
- [x] Use only local Cashfree fixtures and verify safe defaults.
- [x] Compile the storefront, verify offline SEO and scan the client artifact for payment and service-role configuration.
- [ ] Reconcile the hosted migration ledger, historical Seller prerequisites and deployed Edge revisions. Record restoration and rollback evidence.
- [ ] Close Admin authoring, core CSV, Storage, Auth and catalogue staging checks in the [Phase 5B plan](FACTORY1800_PHASE5B_STAGING_ACCEPTANCE_PLAN.md).
- [ ] Approve serviceable cities and PINs, customer rates, partner fees, delivery estimates, reverse pickup and warehouse procedures. Assign a review owner for unresolved historical bookings.
- [ ] Approve legal display, GST and invoice configuration, cancellation and return windows, refund procedure and support escalation.
- [ ] Approve sandbox evidence, finance reconciliation and settlement monitoring. Keep production payments gated pending approval.
- [ ] Verify SMTP, recovery, staff AAL2 enrolment and offboarding, private attachments and retention.
- [ ] Validate the catalogue-backed Apache artifact and cold mobile performance. Assign release and rollback ownership.
- [ ] Obtain launch sign-off. Keep new COD disabled and Vendor activation outside this launch task.

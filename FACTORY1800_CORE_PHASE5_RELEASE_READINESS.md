# Factory1800 core Phase 5 release readiness

Launch uses prepaid Cashfree checkout and manual city delivery. The local implementation and fixture results are recorded in the [manual delivery acceptance report](FACTORY1800_MANUAL_DELIVERY_ACCEPTANCE_REPORT.md). Hosted staging, external Cashfree acceptance and physical delivery partner operations are pending.

## Staging and launch checklist

- [ ] Obtain approval for an isolated Supabase project. Verify migration history, replay through 096, and check the launch service and role grants.
- [ ] Confirm retired provider functions, secrets and callback registrations in the target environment and retire any remnants under separate authorization. Check unresolved historical bookings and retain all evidence until reviewed.
- [ ] Establish partner service cities, coverage PINs, cost, ETA and staff responsibilities. Verify active shipping methods, customer charges and free-shipping thresholds with synthetic carts.
- [ ] Confirm COD is off in shipping configuration. Verify an unsupported address cannot create a Cashfree intent or reserve stock.
- [ ] Obtain separate permission for Cashfree sandbox testing. Follow the [Cashfree configuration guide](FACTORY1800_CASHFREE_CONFIGURATION_GUIDE.md) and verify replay, expiry, full and partial refunds with synthetic transactions.
- [ ] Have an AAL2 warehouse operator perform preparation, QC, packing, partner assignment, handover, delay and delivery across two parcels. Verify customer visibility with a second independent buyer account.
- [ ] Test manual pickup, warehouse receipt, inspection and authorized refund completion. Reconcile stock, payment, refund and parcel evidence. Review legal, support and notification readiness before production authorization.

Production payment activation and deployment require a separate decision.

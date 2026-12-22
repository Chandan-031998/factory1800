# Factory1800 core Phase 4 release readiness

> **Retired.** This document records the earlier provider implementation. The current launch uses the [local delivery partner contract](FACTORY1800_LOCAL_DELIVERY_PARTNER_CONTRACT.md).

| Gate | State |
| --- | --- |
| Implementation and forward migrations | Ready for local review |
| Disposable database, mocked API and Chromium checks | Verified locally. See the [acceptance report](FACTORY1800_CORE_PHASE4_SHIPROCKET_ACCEPTANCE_REPORT.md). |
| External Shiprocket acceptance | **Blocked.** Requires explicit authorization, a verified safe Shiprocket environment, approved pickup identity and charge rules. |
| Hosted Supabase staging acceptance | **Blocked.** Requires a designated isolated project and explicit authorization. |
| Provider-account features | **Unverified.** Live order lookups, COD collectible calculation, document delivery, pickup, reverse, NDR, cancellation, callback behavior and merchant reporting require approved account evidence. |
| Production release | Outside Phase 4 scope. Booking and other provider capabilities default to off. |

The checkout serviceability mode provides advice while existing store rules determine eligibility and the authoritative amount. Phase 4 gates multi-parcel COD provider bookings, unsupported NDR escalation and address changes, and automated weight-discrepancy, RTO and reverse fee ingestion. COD remittance uses authorized AWB-level evidence entry. The pilot uses one approved default warehouse. The adapter allows only the documented Shiprocket API host, so an account isolated on a different provider host would need a verified host configuration before acceptance. Operators reconcile provider-accepted requests with missing references through the existing booking and merchant records.

For approved acceptance, follow the [configuration guide](FACTORY1800_SHIPROCKET_CONFIGURATION_GUIDE.md), compare Factory1800 parcel identity and customer-visible state with the provider, and check the financial and inventory side effects in the isolated project. Keep booking and other external mutation flags off until the acceptance decision.

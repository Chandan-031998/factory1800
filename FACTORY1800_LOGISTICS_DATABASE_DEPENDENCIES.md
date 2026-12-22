# Factory1800 logistics database dependencies

Install the reviewed migration chain through 103 before serving the updated frontend. Migrations 092–097 remain intact. The project still needs the versioned Seller baseline before migration 023 on a fresh Supabase project. [Isolated replay instructions](FACTORY1800_STAGING_SETUP.md)

| Migration | Scope |
| --- | --- |
| [098](supabase/migrations/202612220098_logistics_workspace.sql) | Private order/parcel/shipment queue and an AAL2 warehouse-authorized query for pagination, filters and aggregate statistics. |
| [099](supabase/migrations/202612220099_logistics_records.sql) | Operational parcel records, courier bookings, private evidence, exceptions, reverse pickup metadata and separate partner settlement ledgers. |
| [100](supabase/migrations/202612220100_logistics_coverage.sql) | Explicit pickup origins and destination routes, confidential partner profiles, transactional coverage checks and eligible partner suggestions. Reuses the existing shipment state machine. |
| [101](supabase/migrations/202612220101_logistics_pricing_tracking.sql) | Destination and weight rate overrides, address-aware checkout quote, immutable accepted pricing terms and the sanitized owner tracking projection. |
| [102](supabase/migrations/202612220102_logistics_preferences_returns.sql) | Default method, tracking prefix, packaging defaults and optional proof requirements. Links reverse logistics records to existing return cases. |
| [103](supabase/migrations/202612220103_logistics_partner_documents.sql) | Private partner document bucket and document registry. Adds inactive Standard, Express or Local methods on request. |

The existing order, inventory, package, shipment, return and Cashfree rows remain the operational source of truth. A courier booking is keyed by the shipment ID. Booking details and costs never create a second parcel or start payment. Settlement forward lines are unique by shipment and reverse lines by return case. Recorded payment references are unique, and approval and amounts are checked while holding the settlement row lock. Only an AAL2 administrator can approve settlements or record payments in the current role model.

Shipment evidence uses the private logistics-evidence bucket, with AAL2 order operations authorization. Partner agreements, GST and bank evidence use the separate private logistics-partner-documents bucket, with AAL2 settings authorization. Signed links are short-lived. Buyer tracking exposes only owner-scoped references, status, expected date, timeline and explicitly public messages. Credential management and retention remain operational responsibilities.

An explicitly configured origin activates strict method-specific coverage. Add an origin and confirmed partner routes with verified PINs before re-enabling that method. Local routes require the same city and state as the origin. Intercity and interstate routes require a courier or transportation partner with explicit coverage. Methods without an origin retain the established legacy local coverage for existing installations. Old customer orders retain their recorded addresses, charges and references. COD stays disabled by default.

The existing Cashfree Edge checkout remains the payment boundary. Its server-side writer recalculates the accepted quote. Destination overrides prefer PIN, then city, then method-wide rates. Within a destination specificity, the highest applicable minimum weight wins. Weight tiers require a known weight on every cart variant. A missing weight uses the eligible non-weight rate or the base method. Existing historical order charges are never recomputed.

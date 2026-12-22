# Shiprocket retirement

The current application uses local delivery partners and staff-recorded tracking. Source, browser routes, Edge Function deployment configuration and environment templates no longer include the retired API adapter, authentication, booking, webhook, documents, serviceability, RTO or NDR actions, reverse booking, or COD remittance integration. Active source and compiled browser assets were checked for retired runtime references. No external provider calls were made.

## Database and open work

Migration [092](supabase/migrations/202612220092_retire_shiprocket.sql) retains migrations 087–091 and their historical records. It disables settings and revokes callable provider RPCs, service-role record access and merchant sequence privileges. Migrations [094](supabase/migrations/202612220094_manual_delivery_shipments.sql) and [095](supabase/migrations/202612220095_manual_delivery_returns.sql) use the existing shipment, package and inventory ledgers and retain the historical inspection records.

The SQL suite provisions an unresolved historical booking and confirms the order remains protected. AAL2 Admins can see forward and reverse hold counts in Delivery Partners. The migration does not write a cancellation or delivery outcome for an existing booking. Hosted booking counts are unverified because the work ran against isolated local PostgreSQL. A release owner checks the target project and reconciles genuine outstanding cases from offline evidence before any policy change. If retired functions or provider callback registrations exist in the hosted environment, removal is part of separately authorized release work.

The earlier Phase 4 implementation, acceptance, configuration and contract reports are archived context. The [local delivery contract](FACTORY1800_LOCAL_DELIVERY_PARTNER_CONTRACT.md) is the active setup reference.

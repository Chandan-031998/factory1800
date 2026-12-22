# Manual delivery database manifest

Baseline is migrations 001–091. Install the forward sequence 092–096 in ascending order.

| Migration | Scope |
| --- | --- |
| [092 Retire provider](supabase/migrations/202612220092_retire_shiprocket.sql) | Disables provider settings and storefront COD. Revokes application entry points to provider RPCs and tables. Retains historical booking, reverse-pickup and prepaid-cancellation guards. Adds an AAL2 Admin hold count. |
| [093 Delivery partners](supabase/migrations/202612220093_local_delivery_partners.sql) | Creates one private partner registry with multiple PINs, search, AAL2 management and audited deactivation. Uses current shipping methods and approved method PINs. New prepaid and enrolled COD orders require transactional coverage and are marked for partner assignment. |
| [094 Manual shipments](supabase/migrations/202612220094_manual_delivery_shipments.sql) | Uses existing shipments, package items and fulfilment events. Adds a private assignment and evidence record per shipment, an internal tracking sequence and the owner-only manual tracking projection. |
| [095 Manual returns](supabase/migrations/202612220095_manual_delivery_returns.sql) | Schedules manual reverse pickup through the appropriate delivered partner. Reuses historical parcel inspection records and requires verified warehouse inspection before any saleable stock credit. |
| [096 Shipping ETA](supabase/migrations/202612220096_manual_delivery_eta.sql) | Extends the existing settings RPC to save the customer shipping ETA in the same transaction as price, threshold and PIN rules. |

The shipment keeps its existing order/package linkage, partner name snapshot, tracking number and delivery dates. The private shipment details row holds partner identity, optional reference, pickup and destination snapshot, partner cost, actor and notes. Existing rows remain as recorded. Customers read sanitized parcel fields through the existing owner-only order lookup and cannot invoke shipment or partner mutations. Disable checkout through the existing payment configuration if staged coverage is incomplete.

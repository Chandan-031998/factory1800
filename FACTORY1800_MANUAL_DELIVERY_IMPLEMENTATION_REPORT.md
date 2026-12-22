# Factory1800 manual delivery implementation

The launch flow uses Cashfree for prepaid orders and local partners for delivery. Admin manages the delivery workflow under **Settings → Delivery partners** and **Orders → Platform fulfilment**. Cash on Delivery defaults to off. The existing COD records and authorized backend operations remain available.

| Workflow | Implementation |
| --- | --- |
| Partners | AAL2 settings staff create, view, search, edit and deactivate partners. A partner serves one recorded city and state and can cover up to 250 PIN codes. Settings include contact details, type, estimated days, default partner charge and optional tracking website. |
| Checkout | Delivery requires a matching active local partner and a PIN approved for the selected shipping method. New prepaid and platform-pilot orders recheck coverage in the order transaction. Shipping methods retain the Phase 2A quote, with staff-configured delivery days, charge and free-shipping threshold. |
| Admin fulfilment | Staff prepare, inspect and pack through Phase 2B. Staff assign an eligible partner to each package and record a pickup location, estimate, optional partner reference and cost. Factory1800 issues a unique internal tracking reference. Payment, handover evidence and inventory commitment continue through the existing guarded transaction. |
| Tracking | Owners see package contents, the staff-recorded milestone, partner snapshot, Factory1800 and optional partner references, delivery dates and a distinct customer-facing update. Internal notes, partner contact details and costs remain private. |
| Returns | Staff can arrange a manual pickup through an active partner from the delivered parcels. Ordinary return inspection and Cashfree refunds keep their existing authorization. A returned-to-warehouse parcel requires recorded physical receipt and inspection before saleable units can re-enter stock. |
| Retirement | Migrations and historical records stay in place. Provider configuration and application grants are disabled. Existing unresolved bookings retain guards against replacement and cancellation. |

## Changed areas

- [Settings and partner management](src/pages/admin/DeliveryPartners.tsx), [shipping method settings](src/pages/admin/CoreShippingSettings.tsx), [Phase 2B Admin fulfilment](src/pages/admin/CoreFulfilmentPanel.tsx) and [catalogue return scheduling](src/pages/admin/vendors/CatalogReturnDetail.tsx).
- [Checkout](src/pages/Checkout.tsx), [order detail](src/pages/CustomerOrderDetail.tsx), [shared order tracking](src/components/common/StorefrontTracking.tsx), [partner service](src/services/localDelivery.ts), [fulfilment service](src/services/coreFulfilment.ts) and [RPC types](src/types/database.types.ts).
- [Migration manifest](FACTORY1800_MANUAL_DELIVERY_DATABASE_MANIFEST.md), [removal report](FACTORY1800_SHIPROCKET_REMOVAL_REPORT.md), [acceptance report](FACTORY1800_MANUAL_DELIVERY_ACCEPTANCE_REPORT.md) and [delivery partner contract](FACTORY1800_LOCAL_DELIVERY_PARTNER_CONTRACT.md).

The work is local. Hosted staging, live Cashfree verification and physical partner operations still require authorized acceptance.

# Factory1800 city-wise delivery · HD2 database manifest

[Migration 110](supabase/migrations/202612230110_hd2_same_day_delivery.sql) follows HD1 migration 109 and preserves earlier migrations. Apply the backend before serving the updated Admin and storefront builds in an approved environment. Follow the historical Seller baseline prerequisite before migration 023 on a fresh database.

| Object | Purpose |
| --- | --- |
| `core_hd2_lanes` | Stores window, cutoff, charges, capacity and approved next-day fallback for an existing shipping method and HD1 hub. |
| `core_hd2_variant_origins` | Explicitly associates a SKU’s existing inventory with one local pickup hub and a preparation time per item. |
| `core_hd2_rider_limits` | Stores maximum active jobs per rider. A rider needs a positive limit to receive same-day reservations. |
| `core_hd2_reservations` | Persists the order’s hub, rider, window, fee, release and final fee parcel. It keeps historical promises after capacity is released. |
| `core_hd2_admin` | Authorized logistics settings staff with MFA configure and audit changes. |
| `core_hd2_checkout_offer`, `core_hd2_product_estimate` | Expose only offer or estimate data needed by the storefront. |
| Checkout transaction, capacity and fee triggers | Check eligibility under the existing checkout locks, serialize admission across checkout and assignments, release jobs on canonical order state, and record the snapshotted fee on completion. |
| Existing assignment picker and tracking RPC | Filter promised orders to the reserved rider and add the accepted window after the existing owner check. |

The four new tables have RLS and deny direct frontend access. The canonical checkout writer retains its existing order, provider and stock checks. A transaction-level advisory lock serializes admissions for checkout and managed-rider assignments. Active reservations count against hub windows with overlapping timestamps, including across methods. Lowering a limit affects new admissions and preserves accepted orders.

Verification should use fixtures before any approved rollout. Check matching hub and shipping origin, stock location, rider enrollment, and cutoff and timezone configuration. Leave rollout flags and payment configuration at their approved values. To pause new offers, disable the affected windows and retain the reservations for existing orders. Preserve those rows during any frontend rollback or forward database repair.

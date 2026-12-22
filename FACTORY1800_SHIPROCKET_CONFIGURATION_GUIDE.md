# Factory1800 Shiprocket configuration and acceptance

Use an isolated Supabase project and authorized Shiprocket test account or isolated facility approved by Shiprocket. Obtain explicit approval for external calls and verify wallet, courier, account and pickup permissions with the merchant first. A publicly documented non-chargeable sandbox was not verified. The ordinary API operates on account data. [Shiprocket API usage guidelines](https://apidocs.shiprocket.in/)

| Supabase Edge setting | Initial value |
| --- | --- |
| `SHIPROCKET_API_BASE_URL` | `https://apiv2.shiprocket.in/v1/external` |
| `SHIPROCKET_API_EMAIL` | `your-api-user@example.test` |
| `SHIPROCKET_API_PASSWORD` | `your-api-password` |
| `SHIPROCKET_WEBHOOK_TOKEN` | `your-webhook-token-at-least-24-characters` |
| `SHIPROCKET_ENABLED` | `false` |
| `SHIPROCKET_EXTERNAL_ACCESS_APPROVED` | `false` |
| `SHIPROCKET_SERVICEABILITY_ENABLED` | `false` |
| `SHIPROCKET_BOOKING_ENABLED` | `false` |
| `SHIPROCKET_REVERSE_ENABLED` | `false` |
| `SHIPROCKET_NDR_ENABLED` | `false` |
| `SHIPROCKET_COD_RECONCILIATION_ENABLED` | `false` |

1. Verify baseline 086 in the isolated project. Apply migrations 087–091 and configure the `shiprocket-logistics` and `carrier-events` Edge functions. Both use application-level authentication. The standard Supabase server variables remain Edge-only.
2. Create a dedicated API user with the minimum approved modules in the isolated Shiprocket account. Provide Edge secrets through Supabase. The browser requires its usual public Supabase settings.
3. Verify the existing pickup’s exact name and PIN using the merchant account. In Admin Settings, record that warehouse, approved shipping method codes and any allowed courier IDs. Leave new bookings, COD, reverse and report entry off while reviewing configuration. Use synthetic buyers, products, addresses, parcels and returns.
4. After approval for read-only calls, enable the master and external access flags. Verify the listed warehouses and enable serviceability to test eligible and ineligible destinations. Use the optional estimated grams for checkout advice. Actual package checks always use measured dimensions and weight.
5. Configure the merchant callback with HTTPS at `https://your-neutral-staging-domain.example/functions/v1/carrier-events` and the same security token held in Edge. Verify the whole callback URL satisfies Shiprocket’s prohibited substring rules. Only the approved test environment may deliver synthetic events.
6. After separate charge-safety and mutation approval, set the Edge booking flag and Admin booking policy for the approved test window. Review a prepaid parcel, test that an unpaid order fails, and verify the single-parcel COD total separately before assigning AWBs. Confirm label privacy, pickup evidence, warehouse handover and cancellation recovery before accepting the integration.
7. Enable reverse, NDR or COD reconciliation separately for explicitly approved scenarios. Import evidence from the authorized merchant report with synthetic AWBs. Cashfree payment and refund settings are separate.
8. Disable new carrier booking and return requests at the end of acceptance. Keep the permitted provider reads and callback active long enough to reconcile existing claims, then disable external access as appropriate.

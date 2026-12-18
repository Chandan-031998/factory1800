# Phase 8C cutover action matrix

| Module | Active route | Dependency | Evidence | Cutover action |
| --- | --- | --- | --- | --- |
| Dashboard | `/dashboard` | `vendor_dashboard_summary` | local build/tests | Stage migration 058 and validate approved/denied personas. |
| Orders/shipping | `/orders`, `/shipping` | `vendor_fulfilment_list` | C6A source validation | Validate tenant scope and cursor results in staging. |
| Returns | `/returns` | restricted cases + fulfilment labels | C6B source validation | Validate unmatched historical item handling. |
| Banking/documents/onboarding | `/onboarding`, `/documents` | Phase 4/8C RPCs and signer | source validation | Verify migration 056, Vault and signer. |
| Notifications | `/notifications` | direct wildcard notification select | unresolved | Confirm 057 allowlist or replace projection. |
| Settlements | `/settlements` | settlement RPC plus direct transactions | unresolved | Confirm retained transaction projection/replace it. |
| Marketing/reviews/reports | routes retained | no database access | C6D validation | Add narrow contracts only after business approval. |

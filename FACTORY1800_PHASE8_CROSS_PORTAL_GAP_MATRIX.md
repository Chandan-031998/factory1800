# Phase 8B cross-portal gap matrix

The supplied Admin matrix contains 100 rows. This Vendor checkout cannot prove Admin route execution; classifications below group every baseline Vendor feature range and distinguish Admin-only actions.

| Admin action class / VEN IDs | Identity | Vendor counterpart | Classification | Owner / priority |
|---|---|---|---|---|
| Dataset review/publication VEN-001–009 | dataset/media UUID | submit/correct/view history | Matched but not staging verified | Shared / P1 |
| Assignment/catalogue VEN-010–014 | assignment/variant UUID | confirm/propose/adjust | Matched but not staging verified | Shared / P1 |
| Verification/category VEN-015–020 | vendor/category/evidence UUID | request/evidence/onboarding | Deployment dependency (052) | Shared / P1 |
| Fulfilment/return VEN-021–027 | vendor-order/return UUID | status/issue/response | Matched but RLS/read projection unverified | Shared / P1 |
| Commercial/Studio VEN-028–033 | quote/studio assignment UUID | commercial actions; Studio portal | Contract mismatch / disconnected Studio focus | Vendor+Shared / P1 |
| Finance VEN-034–044 | settlement/invoice/version UUID | read/question/claim | Deployment dependency (053–054) | Shared / P0 |
| Support VEN-046–047 | ticket/message/attachment UUID | create/reply/reopen/read | Vendor action incomplete: related picker/focus and browser proof | Vendor / P1 |
| Admin pricing, publication, shipping, payment, settlement decision | Admin entity UUID | read/notification only | Admin-only; no Vendor action required | Admin |
| Notifications all ranges | deep-link UUID | safe destination validation | Matched locally for common routes; producers/staging delivery unverified | Shared / P1 |

No claim is made that route registration proves a corresponding Admin action. Contract parameter names for Phase 4–7 are source-aligned; actual response and notification compatibility await migrated staging.

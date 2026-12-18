# Phase 8B Seller action matrix

| Feature group | Vendor action | Route/component | Contract/identity | Status |
|---|---|---|---|---|
| VEN-001–009 | Create/edit/submit dataset, media and corrections | `/products/*` | vendor product/media; Phase 1 services | Locally connected; media staging dependency |
| VEN-010–014 | View/confirm assignment; adjust assigned variant stock | `/assigned-products/*`, `/inventory` | assignment/variant UUID; catalogue assignment RPCs | Locally tested helpers; RLS pending |
| VEN-015–020 | Category expansion, document evidence, onboarding | category/doc/onboarding routes | vendor/category/evidence UUID; Phase 4 RPCs | Connected, shared acceptance pending |
| VEN-021–027 | Fulfilment status, issue, pickup, returns | orders/shipping/returns | vendor-order / return-case UUID | Locally connected; direct reads require RLS verification |
| VEN-028–033 | Commercial and Studio quotation/production | commercial/custom routes | quote/assignment IDs | Commercial connected; Studio has contract/read-route gaps |
| VEN-034–035 | Ledger and settlement visibility | transactions/settlements | vendor/settlement UUID | Phase 6 local UI; 054 pending |
| VEN-036–038 | Structured supplier invoice claim/original | invoices routes | invoice/version/order-item UUID | Phase 5 local UI; 053/private bucket pending |
| VEN-040–044 | Settlement statement, payment advice, question | settlement routes | settlement UUID | Local UI/RPC; payment metadata needs staging |
| VEN-046–047 | Support ticket/conversation | support routes | ticket/message/attachment UUID | Local RPC UI; picker/record focus incomplete |

Admin-only actions (catalogue publication, retail pricing, payment confirmation, settlement creation, dispute resolution, support status/priority) are intentionally not Vendor gaps.

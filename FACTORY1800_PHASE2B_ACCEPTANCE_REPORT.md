# Factory1800 Phase 2B acceptance report

## Evidence summary

| Check | Outcome and evidence |
| --- | --- |
| Migration replay | Pass. All 76 migrations replayed on a temporary, Unix-socket-only PostgreSQL instance. The replay committed 070 before 071 and used a separate database for each test cohort. |
| Phase 2A integrity | Pass. 37 SQL assertions covered checkout intent and quote integrity, idempotency, inventory and coupon contention, carrier evidence gates, refund evidence, RLS/MFA and financial reporting. |
| Phase 2B integrity and concurrency | Pass. 78 assertions in the [executable SQL fixture](supabase/tests/core_phase2b_fulfilment.sql) exercise the workflow and real concurrent dispatch under database locks. |
| Existing regressions | Pass. Vendor allocation and order operations, vendor inventory concurrency, Custom Studio phases 2–5, and Studio configured-price SQL tests. |
| Browser fixtures | Pass. 11 Chromium tests across the new fulfilment spec, checkout retry, catalogue settlements and Studio manufacturing. The fixtures stub Supabase responses. |
| Static and build checks | Pass. ESLint, TypeScript, 34 unit tests, production-mode Vite compilation and offline sitemap generation. The compile reported the existing main chunk above Vite’s 500 kB warning threshold. The invoice edge function passed a syntax check. SQL verified the final invoice quantity and total. |
| Authorized Supabase staging | **NOT VERIFIED**. Real PostgREST gateway discovery, live MFA, signed storage paths and edge PDF generation still need staging acceptance. No production data was used. |

## Mandatory acceptance scenarios

| # | Scenario | Expected outcome and actual evidence |
| --- | --- | --- |
| 1 | Platform COD checkout | **Pass, SQL.** Order confirms, maintains its original checkout key, snapshots the rate and creates zero vendor child orders. Nonapproved product carts are rejected during the pilot. |
| 2 | Admin receives the order | **Pass, SQL and browser.** AAL2 warehouse reads the confirmed order. Browser fixture shows the same order in Admin Orders and opens the pilot panel. |
| 3 | Product preparation | **Pass, SQL and browser.** SKU and quantities are validated, an overpick and a wrong SKU are rejected, and a corrected shortage advances to inspection. |
| 4 | QC failure blocks packing and dispatch | **Pass, SQL.** Failed QC rejects package creation and there is no eligible parcel to hand over. |
| 5 | Successful reinspection | **Pass, SQL.** A later pass makes the same line ready to pack, with both results retained. |
| 6 | Package and quantity validation | **Pass, SQL.** Package contents are bounded by remaining units. Corrected and voided parcels retain staff history. |
| 7 | Two packages on one order | **Pass, SQL and browser.** Independent package and shipment records belong to one parent. |
| 8 | Duplicate allocation | **Pass, SQL.** Allocation above the remaining line quantity is rejected. |
| 9 | Dispatch without evidence | **Pass, SQL.** Both an invalid transition and a handover with missing proof are rejected. The legacy shipment writer cannot bypass the pilot. |
| 10 | Duplicate dispatch | **Pass, concurrent SQL and browser fixture.** Two database sessions sent the same operation while one held the order lock. The second waited, received the same result, and stock moved once. The browser reuses operation IDs after a failed response. |
| 11 | Partial dispatch | **Pass, SQL.** The first parcel committed one unit, left the other unit reserved, and kept the parent order packed. |
| 12 | Customer package tracking | **Pass, SQL and browser.** Parcels show their own status, item quantity and valid tracking link. Handover evidence stays private. |
| 13 | Other buyer denied | **Pass, SQL.** Direct shipment reads and order-number tracking exclude other buyers. |
| 14 | COD after delivery | **Pass, SQL.** Delivery leaves COD pending. |
| 15 | Authorized COD receipt | **Pass, SQL.** AAL2 Admin confirms the correct amount with a date, reference and evidence. Warehouse cannot declare payment. |
| 16 | Duplicate COD reference | **Pass, SQL.** The same operation replays once. Reusing the reference on a different order is rejected. A short collection remains pending. |
| 17 | Cancellation before dispatch | **Pass, SQL.** Retrying customer cancellation releases reservations and coupon use once. |
| 18 | Cancellation after dispatch | **Pass, SQL.** Buyer and warehouse cancellation are refused after a physical handover. |
| 19 | Partial cancellation | **Pass, SQL.** Original line quantity stays three. Cancelling one leaves two active and correctly reallocates the original discount, tax, coupon and balance. |
| 20 | Full and partial returns | **Pass, SQL and browser.** Buyers select quantities. Over-return is rejected, remaining eligibility reduces after completion, cumulative returns are bounded, and a single full case can refund its eligible shipping charge. |
| 21 | Damaged stock quarantined | **Pass, SQL.** Warehouse records quarantine after receiving the damaged item. Available stock does not increase. |
| 22 | Saleable return | **Pass, SQL.** Replaying disposition records one return movement and restores one inspected saleable unit. |
| 23 | Replacement integrity | **Gated.** The pilot rejects exchange/legacy return entry points and exposes no replacement reservation or dispatch action. A linked, separately reserved replacement contract remains outstanding. |
| 24 | Refunds and reporting | **Pass, SQL.** Excess refund rejected, verified partial refunds total exactly, a full external refund reconciles, and revenue, collected COD, net sales and cancelled-quantity reporting agree. |
| 25 | Existing vendor allocation | **Pass, SQL regression.** Existing marketplace allocation and operational tests pass. A mixed-stock pilot order using real vendor actors remains a staging check. |
| 26 | Existing Custom Studio | **Pass, SQL and browser fixtures.** Existing scenarios include configured price, stage/finance regressions and Studio order tracking. |
| 27 | Shipping and quote synchronization | **Pass, SQL.** Admin rate matches the persisted order quote, unknown and COD-disabled PINs are rejected, and browser clients cannot bypass the AAL2 command by updating the canonical COD setting. |
| 28 | Phase 2A integrity | **Pass, SQL regression.** The existing Phase 2A fixture runs on the complete 001–076 schema with the pilot disabled. |

## Outstanding acceptance

Verify the real gateway and Auth/Storage integration in a separately authorized staging project. Cover a real staged mixed assortment rejection, invoice PDFs and signed delivery, customer notification visibility, actual physical handover evidence, and the operational treatment of returned-to-origin parcels. The replacement workflow remains gated. Partial cancellation currently applies to eligible unpaid COD orders before packing. No test calls Cashfree, Shiprocket or production.

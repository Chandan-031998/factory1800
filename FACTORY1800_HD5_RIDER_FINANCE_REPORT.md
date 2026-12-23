# Factory1800 rider finance · HD5

HD5 extends the existing logistics settlement ledger. Managed riders can view earnings and performance. Authorized Admin staff can configure rates and holds, review collections, and continue using the existing settlement approval and payment recording workflow.

## Workbook requirements implemented

The business reference is `Delivery_OTP_COD_Turnkey_v9.xlsx`. `Dashboard!B5:J12` supplies the configurable ₹65 example, rider activity measures, cash held and payout readiness. `Order_Tracker!G3:R3` supplies the prepaid and COD distinctions, expected and reported collection, cash and UPI, mismatches and evidence concepts. `Rider_Settlements!A2:M6` supplies the hold, deposit and payout stages. HD5 uses Factory1800's existing orders, assignments, HD4 verification and settlement records. The workbook remains a requirements reference.

## Rider earnings

- Finance can set the standard parcel delivery and reverse pickup fees for future assignments. A blank override keeps the existing fee. Existing HD2 promised per-order rider fees take precedence, including split parcels.
- Authorized staff can add a documented additional charge, incentive or signed manual adjustment when preparing a settlement. The normal statement approval controls when it becomes payable.
- Earnings shows today, this week and this month in India time. It distinguishes unbatched eligible charges, proposed statements, approved earnings, recorded payouts and total outstanding balance. Riders can open the existing statement and transaction history.
- Admin can run and export a rider report with delivered, verified and OTP-verified counts, payable work, current undeposited cash, credited deposits and UPI, and unresolved collection discrepancies.

## Future doorstep collection

The independent collection gate is off by default. Its future workflow uses one collection case per unpaid COD order, assigned to one parcel and one current managed rider. The rider can report cash or UPI. A mismatch remains under review. Finance records evidence of a cash deposit or a credit to the configured Factory1800 merchant account, then explicitly verifies collection. Reconciliation can hold earnings while the case remains unresolved. Approved staff can record actual payouts against the existing ledger.

No workbook data, Apps Script, Google Forms, phone numbers, payment handles or sample OTPs were imported. No provider calls, bank transfers, new COD checkout or live configuration changes were made.

- [Migration 113](supabase/migrations/202612230113_hd5_rider_finance.sql)
- [Finance contract](FACTORY1800_HD5_RIDER_FINANCE_CONTRACT.md)
- [Test results](FACTORY1800_HD5_RIDER_FINANCE_TEST_RESULTS.md)

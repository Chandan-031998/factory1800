# HD5 rider finance contract

## Earnings and recording

- All amounts are integer paise. Finance can configure optional per-rider forward and reverse fees, an eligibility waiting period and an optional verified-code requirement for forward fees. ₹65 is an example entry. HD2's existing order reservation retains its promised rate. Standard fulfilment and settlement retain the existing parcel-based charge and reverse-return conventions.
- Shipment and return earnings reuse the existing distinct settlement line keys. Optional typed extras are recorded on the statement and included in its existing adjustment total. The same approval controls apply to eligible fees and extras. Historic source records and existing statement amounts are preserved.
- Eligible charges are completed work available to batch. Proposed amounts are awaiting approval. Approved amounts reflect approved statements. Recorded payouts come from existing payment records. Outstanding is the total unpaid balance on approved statements, across reporting periods. Period payout totals use the recording date. Period proposal and approval totals use the respective statement creation and approval dates.
- The approval and payment paths recheck forward reconciliation and configured waiting holds. A held statement can go through the existing disputed and under-review states. A replay of a payment with the same normalized reference, settlement, amount and method returns the previous result. Duplicate references and overpayments are rejected. The system records payments that staff already made. It does not initiate transfers or deduct wages automatically.
- Rider views use the existing approved membership and MFA gate and access only the signed-in rider's earnings. The rider collection report is an operational assertion, distinct from finance approval.

## Doorstep collection

| Stage | Authority and effect |
| --- | --- |
| Enablement | A private database-owner setting defaults to off. The storefront COD checkout gate is independent. UPI receipts require the configured merchant-account identifier. |
| Open | MFA-protected finance staff designate one current, handed-over parcel from an unpaid COD order. The expected amount is the canonical order total. The one-case-per-order constraint prevents split parcels from collecting the full order value twice. |
| Report | The assigned approved rider reports the amount and cash or UPI channel. Reports are retained as timestamped operations. A rider can correct the amount while the case is open. The channel is fixed after the first credited receipt. |
| Receipt | MFA-protected finance staff attest that they checked a deposit or merchant credit against independent records and attach a private finance document. A full charge can be assembled from partial receipts. References and evidence paths are unique. A rider screenshot or bare UPI reference is insufficient. |
| Verify | Finance explicitly verifies a delivered order when reported and independently received amounts match the expected amount. The case has its own verified status. The existing payment ledger remains the authority for order payment status and rejects confirmation of a tracked case before reconciliation. |
| Hold | Unreconciled managed-rider COD stays out of earnings eligible for settlement. Discrepancies stay visible to finance. Historical paid COD without an HD5 case continues to use its legacy status. OTP is delivery evidence and is independent of verified collection. |

Amounts due or held never reduce a rider statement automatically. After delivery, cash held means the rider-reported cash amount minus recorded deposits, floored at zero. Collection balance metrics include current records, while the displayed performance and payout activity respect the selected India-time period. HD5 does not send collection instructions or change the customer payment flow.

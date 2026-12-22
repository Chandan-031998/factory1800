# Factory1800 settlement and notification contract

## Settlement accounting

The Admin logistics ledger determines eligible forward and reverse charges. The original amount function sums the approved statement's forward and reverse lines. Approved payable equals the line total plus the signed adjustment. Paid equals the sum of recorded ledger payments. Outstanding equals approved payable less paid. Historical records retain their original amounts and references.

Draft or disputed statement amounts are proposed. Unallocated charges are eligible for Admin review. Only approved, partially paid or paid statements enter approved totals and balances. Estimates on shipment reports reflect the dispatch estimate and have no effect on payable amounts. Finance approval and payment recording continue through the existing Admin RPC. Partner clients see the necessary masked payment reference, method, recorded amount and date.

## Reporting dates and denominators

| Metric | Record date or denominator |
| --- | --- |
| Assignments, awaiting acceptance and pending pickups | Assignment date. Acceptance and pickup queues also require the assignment to remain current and undispatched. |
| Active deliveries | Verified physical handover date, with a parcel still in an active state. |
| Completed deliveries and RTO | Canonical delivery timestamp or warehouse-confirmed RTO timestamp. |
| Exceptions and reattempts | Partner attempt timestamp or recorded staff exception, and staff reattempt decision time respectively. |
| Reverse pickup | Current assignment creation for period totals, excluding cancelled or superseded assignments. History includes redacted previous assignments. |
| Approved and outstanding amounts | Approval date. Outstanding is the current balance on the statements approved in the selected period. |
| Recorded payments | Ledger payment date, regardless of the statement's approval date. |
| Delivery success | Verified deliveries divided by verified deliveries plus warehouse-confirmed RTOs in the selected period. |
| Mean delivery duration | Completed parcels with valid handover and delivery timestamps. The duration begins at verified handover. |

Date filters use India calendar dates and an inclusive end date. Missing and nonterminal outcomes are excluded from the outcome denominator. The portal pages exports using the same report filters and checks page counts and duplicate IDs. Text cells beginning with spreadsheet formula markers after leading whitespace are quoted and neutralized.

## Notification scope

Assignment, schedule changes, case reviews, settlement approval and payment events generate in-app notifications keyed to their source event. An eligible partner sees a reminder for an undispatched, confirmed pickup due within 24 hours. Repeated refreshes for the same scheduled pickup do not create duplicates. Read state belongs to the authenticated account. Links open scoped parcel, return, statement or payment views. Superseded assignments expose only the existing redacted history. Old notifications retain generic descriptions and do not grant access to the underlying record.

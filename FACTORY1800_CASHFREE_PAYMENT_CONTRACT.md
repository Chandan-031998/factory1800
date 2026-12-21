# Cashfree payment contract

## Provider operations

Factory1800 pins Payment Gateway API `2026-01-01` and sends the Cashfree client headers from Edge only. The adapter targets `https://sandbox.cashfree.com/pg`. Cashfree documents the production gateway as `https://api.cashfree.com/pg`. [Cashfree Payment Gateway API](https://www.cashfree.com/docs/api-reference/payments/latest/overview)

| Operation | Contract |
| --- | --- |
| Create and recover | `POST /orders` uses the local order UUID as `x-idempotency-key`. `GET /orders/{order_id}` looks up the stable merchant reference before POST and after a transient or ambiguous error. The SDK session goes to the verified owner. [Create Order](https://www.cashfree.com/docs/api-reference/payments/latest/orders/create-order) [Get Order](https://www.cashfree.com/docs/api-reference/payments/latest/orders/get-order) |
| Verify attempts | `GET /orders/{order_id}/payments` supplies the payment identity, status, amount, currency and captured indicator. Payment status comes from authenticated reads. [Get Payments for an Order](https://www.cashfree.com/docs/api-reference/payments/latest/payments/get-payments-for-an-order) |
| Terminate | `PATCH /orders/{order_id}` requests `TERMINATED`. A subsequent order and attempts read determines when stock can be released. `TERMINATION_REQUESTED` retains the reservation. [Terminate Order](https://www.cashfree.com/docs/api-reference/payments/latest/orders/terminate-order) |
| Refund | `POST /orders/{order_id}/refunds` uses the persisted request UUID as idempotency key and a stable merchant refund ID. `GET /orders/{order_id}/refunds/{refund_id}` establishes status. Only verified `SUCCESS` posts a financial refund. [Create Refund](https://www.cashfree.com/docs/api-reference/payments/latest/refunds/create-refund) [Get Refund](https://www.cashfree.com/docs/api-reference/payments/latest/refunds/get-refund) |
| Webhook | `cashfree-webhook` requires version `2026-01-01`, a delivery idempotency key, signature and millisecond timestamp. Signature verification uses the exact timestamp and request bytes with the documented HMAC-SHA256 formula. Delivery handling covers `PAYMENT_SUCCESS_WEBHOOK`, `PAYMENT_FAILED_WEBHOOK` and `PAYMENT_USER_DROPPED_WEBHOOK`. [Payment webhook contract](https://www.cashfree.com/docs/api-reference/payments/latest/payments/webhooks) [Verify signature](https://www.cashfree.com/docs/payments/online/webhooks/signature-verification) |

## Local order and payment states

- `pending` holds stock. A failed or dropped attempt remains retryable while the provider’s order is active. A pending attempt prevents release until the provider reports a conclusive outcome.
- `paid` means an authenticated matching capture owns the accepted payment slot and the reservation exists. Phase 2B continues through preparation, quality inspection, packing, shipment, dispatch and delivery.
- `expired` means the provider confirmed a terminal unpaid state with conclusive attempts, or the local hold elapsed before any provider creation was attempted and no provider order was found. The transaction releases stock and coupon usage once.
- `exception` means a captured transaction requires finance review before automatic confirmation. Extra captures remain separate receipts after a valid confirmation. A late capture stays recorded without reopening the cancelled order. A provider-creation timeout that remains unresolved retains the hold.
- `cancelled_refunded` follows a verified full pre-handover cancellation refund. An inspected return refund updates refund and payment status while preserving the return and inventory history.

All internal money is integer paise. Currency mismatches are held in the queue and excluded from INR receipt totals. Signed deliveries are persisted in `payment_events` before reconciliation. Pending provider responses return a retryable HTTP error when they are missing the claimed payment attempt. Replays use the same delivery and payment identities. The webhook accepts up to 64 KiB and a timestamp window of 72 hours with five minutes of future clock tolerance.

## Refunds and reconciliation

Requests move from requested to processing, succeeded or rejected. The requesting Admin reserves capacity under the parent order lock before the first network call. The payment and refund IDs, currency and amount must match on the provider read. Completed inspected case limits and all pending or completed requests count toward the applicable caps. The legacy external-refund ledger action rejects Cashfree orders. Finance uses **Retry existing refund** for a previously reserved request whose provider result is unknown.

Run **Reconcile a batch** from the Admin Payments workspace, or use the authenticated `cashfree-checkout` action `reconcile` from an authorized runner with a valid AAL2 finance identity. This reads at most four pending or exception payment intents and four requested or processing refunds per invocation. Use non-overlapping executions and check the returned counts. The runner only reads provider payment and refund status. For exceptional orders, use **Refresh payment status** with the existing order ID. Keep the hosted schedule disabled.

With the settlement flag enabled, an AAL2 Admin can import merchant-level summaries through the documented `POST /settlements` endpoint. The UI requests seven days one page at a time. The Edge contract accepts a date window up to 31 days and a provider cursor. The import deduplicates by Cashfree settlement ID and ignores a pending update after reported success. Only processed successful summaries enter dated settlement totals. Fee, tax, signed adjustment and net transfer fields stay separate from collections and refunds. [Cashfree Get All Settlements](https://www.cashfree.com/docs/api-reference/payments/latest/settlement-reconciliation/get-all-settlements)

The merchant-level response contains aggregated adjustments. Order-level settlement allocation, unmatched line detection and refund-specific adjustment breakdowns await a verified transaction-level contract and merchant entitlement. Use the Cashfree merchant reports to match settlement IDs and UTRs to underlying transactions and bank credits. [Cashfree settlement and reconciliation guide](https://www.cashfree.com/settlement-and-reconciliation-guide/)

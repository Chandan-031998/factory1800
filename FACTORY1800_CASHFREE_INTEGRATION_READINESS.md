# Factory1800 Cashfree integration readiness

This is a read-only review for Phase 3. Storefront checkout remains COD-only. Phase 3 requires authorized Cashfree sandbox credentials, an isolated Supabase project and explicit approval before adding a gateway adapter.

## Existing contracts

| Area | Current state | Required Phase 3 work |
| --- | --- | --- |
| Checkout | The browser submits shipping address, optional saved address ID, delivery method, coupon and accepted checkout terms with an idempotency key. The Edge function calls the security-definer `create_order` overload. The server locks the cart, recomputes terms and rejects stale or duplicate-changed intent. | Introduce an explicit online order-intent path that uses the same pricing validation, fulfilment ownership and idempotency. Keep original COD behaviour and order signatures compatible. |
| Order state | `orders` stores checkout terms, shipping/billing snapshots, financial amounts, payment method/status, expiry and inventory commit/release markers. COD starts confirmed and pending. | Confirm an online order only under an agreed server-side verification transition and handle uncertain or successful attempts consistently with hold expiry. |
| Payments and events | `payments` identifies provider transaction, order, currency, amount and status. `payment_events` has the provider and external event identifier with a unique pair. Finance uses the paid/refunded ledger. | Add a validated mapping between local intent, Cashfree order and payment attempts. Retain request/event identities and safe failure context. Confirm currency and amount before applying the ledger transition. |
| Holds and expiry | Phase 2A reserves stock at order creation. The existing non-COD expiry routine handles its current abandoned order states. Phase 2B commits stock only when payment is eligible and the parcel is handed over. | Specify the online hold duration, release conditions and exactly-once cleanup. Reconcile provider timing before releasing an uncertain hold. A confirmed capture after hold release requires finance reconciliation and an explicit stock decision. |
| Refunds and reconciliation | Existing Admin workflows record a confirmed external refund, and pilot returns cap the amount by eligible lines and the collected balance. Document generation consumes existing verified ledgers. | Add an authorized refund initiation path, track provider acceptance and terminal settlement separately, and reconcile against the original payment before posting a verified refund. |
| Studio and fulfilment | Custom Studio has its own optional Razorpay integration. The manual pilot defaults off. | Keep the integration limited to catalogue checkout. Existing Studio payment and manufacturing paths, Shiprocket and vendor activation stay separate. |

## Required backend connections

1. Create Cashfree orders on the server using the previously accepted amount and currency. Return the provider checkout session to the authenticated owner and reuse the provider order for a repeated matching local attempt. [Cashfree Create Order](https://www.cashfree.com/docs/api-reference/payments/latest/orders/create-order)
2. Add a dedicated callback for verified events. Preserve the raw request for the provider's supported signature verification, apply the existing event uniqueness strategy, and reconcile ambiguous events through documented provider queries. The browser return displays or refreshes status from Factory1800. [Cashfree webhook verification](https://www.cashfree.com/devstudio/preview/pg/tools/webhookVerification)
3. Add scheduled reconciliation for unfinished attempts, hold expiry, duplicate callbacks and amounts that need manual investigation. Keep financial reporting based on verified ledger entries and adapt receipts only after verification.
4. Initiate refunds for eligible verified payments using a stable refund reference. Track the provider refund lifecycle before posting final ledger entries and exposing updated documents. [Cashfree Create Refund](https://www.cashfree.com/docs/api-reference/payments/latest/refunds/create-refund)

## Proposed sandbox acceptance

- Prove a healthy online checkout from accepted quote and reserved stock through one verified captured payment and eligible dispatch. Verify COD and Studio independently.
- Induce a provider request timeout and repeat the same checkout key. Verify one local order, one provider order, the same accepted quote and one reservation.
- Test failed and pending attempts, multiple attempts per provider order, duplicate and delayed verified events, incorrect amount/currency and rejected webhook authentication. Confirm no duplicate receipt, stock movement or notification.
- Expire an abandoned checkout and verify one hold release. Reconcile a late capture before permitting shipment.
- Verify partial and full refunds, replay safety, an excessive refund rejected by the backend, delayed provider refund completion, payment receipts and settlement reconciliation.
- Verify buyer isolation, finance AAL2, provider credentials restricted to server configuration, and redacted operational logs.

Sandbox execution and merchant configuration are **NOT VERIFIED**. No gateway call, deployment or production credential was used for this review.

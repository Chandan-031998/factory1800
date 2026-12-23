# Factory1800 SmsHorizon configuration guide

**Status is pending.** The shared [delivery messaging contract](supabase/functions/_shared/delivery-messaging.ts) has a disabled adapter. Setting credentials alone does not activate it. The current customer delivery code stays in authenticated Order Details.

## Prepare for a later approved staging setup

1. Confirm the account, allowed transactional routes, sender header and approved message templates with SmsHorizon. Confirm the applicable DLT entity, header and template configuration with the provider. Keep WhatsApp utility messaging separately gated until its business account and templates are approved. [SmsHorizon transactional SMS](https://www.smshorizon.in/transactional-sms)
2. Agree template mappings for delivery OTP, order confirmation, out for delivery and delivery confirmation. Resolve the customer's registered phone in trusted backend code. Use an authorized sender and the approved template with only the variables it requires.
3. Add the future provider implementation and an explicit environment-specific send flag that defaults to disabled. Define the credential names when implementing that adapter. Store the values in **Supabase Edge Function Secrets** for the approved staging environment. Browser environment variables and the repository contain no provider credentials. [Supabase Edge Function secrets](https://supabase.com/docs/guides/functions/secrets)
4. Use synthetic input, a mocked provider and expired-code fixtures first. Verify event deduplication, bounded retries, no retry past OTP expiry, strict callback authentication if delivery callbacks are added, and an auditable outcome that omits the OTP, full recipient and message body. Provider delivery receipts concern message delivery. The HD4 challenge and the existing fulfilment workflow remain the authority for parcel delivery.
5. After separate hosted approval, use the provider's current authenticated interface and consenting staging recipients. Approve production sender activation separately. [SmsHorizon API documentation](https://www.smshorizon.in/sms-api)

Cashfree configuration, new COD checkout, external rider enrollment and real payouts are independent of this messaging handoff.

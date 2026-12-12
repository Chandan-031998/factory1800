export async function verifyWebhook(body: Uint8Array<ArrayBuffer>, signature: string, secret: string) {
  if (!/^[a-f\d]{64}$/i.test(signature)) return false
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['verify'])
  const digest = Uint8Array.from(signature.match(/../g)!, value => parseInt(value,16))
  return crypto.subtle.verify('HMAC',key,digest,body)
}

export const isUuid = (value: unknown): value is string =>
  typeof value === 'string' && /^[a-f\d]{8}(?:-[a-f\d]{4}){3}-[a-f\d]{12}$/i.test(value)

type Entity = { id?: string; status?: string; reference_id?: string; amount?: number; currency?: string; payment_id?: string; amount_paid?: number }
export type RazorpayEvent = { event?: string; payload?: Record<string,{entity?: Entity}> }

export function captureEvent(body: RazorpayEvent, id: string) {
  const link = body.payload?.payment_link?.entity
  const payment = body.payload?.payment?.entity
  const refund = body.payload?.refund?.entity
  const event = body.event
  if (event === 'refund.processed' && refund?.status === 'processed') {
    return { event_id:id, event_type:'refund', attempt:null, provider_order:null,
      transaction_ref:refund.id, amount:refund.amount, currency:refund.currency, original_ref:refund.payment_id }
  }
  if (!isUuid(link?.reference_id) || !link?.id) return null
  if (event === 'payment_link.paid' && link.status === 'paid' && payment?.status === 'captured' &&
      payment.amount === link.amount && link.amount_paid === payment.amount) {
    return { event_id:id, event_type:'captured', attempt:link.reference_id, provider_order:link.id,
      transaction_ref:payment.id, amount:payment.amount, currency:payment.currency }
  }
  if ((event === 'payment_link.expired' && link.status === 'expired') ||
      (event === 'payment_link.cancelled' && link.status === 'cancelled')) {
    return { event_id:id, event_type:link.status, attempt:link.reference_id, provider_order:link.id,
      transaction_ref:null, amount:null, currency:null }
  }
  return null
}

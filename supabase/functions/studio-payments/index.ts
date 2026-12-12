import { createClient } from 'npm:@supabase/supabase-js@2.120.0'
import { captureEvent, isUuid, verifyWebhook } from './webhook.ts'

const headers = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, x-client-info, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Cache-Control': 'no-store',
}
const reply = (body: object, status = 200) => Response.json(body,{ status,headers })
const options = { persistSession:false, autoRefreshToken:false } as const

Deno.serve(async request => {
  if (request.method === 'OPTIONS') return new Response(null,{status:204,headers})
  if (request.method !== 'POST') return reply({error:'Method not allowed'},405)
  const origin = Deno.env.get('SUPABASE_URL')
  const anon = Deno.env.get('SUPABASE_ANON_KEY')
  const service = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  if (!origin || !service || !anon) return reply({error:'Payment service is unavailable'},503)
  const system = createClient(origin,service,{auth:options})
  const hookSecret = Deno.env.get('STUDIO_RAZORPAY_WEBHOOK_SECRET')
  const signature = request.headers.get('x-razorpay-signature')
  if (signature || request.headers.has('x-razorpay-event-id')) {
    if (!hookSecret) return reply({error:'Payment webhook is disabled'},503)
    const id = request.headers.get('x-razorpay-event-id')
    if (!signature || !id || id.length>160 || Number(request.headers.get('content-length'))>262144) return reply({error:'Invalid webhook'},400)
    const raw = new Uint8Array(await request.arrayBuffer())
    if (raw.length>262144 || !await verifyWebhook(raw,signature,hookSecret)) return reply({error:'Invalid webhook signature'},401)
    let payload
    try { payload = JSON.parse(new TextDecoder().decode(raw)) } catch { return reply({error:'Invalid webhook payload'},400) }
    if (!payload || typeof payload !== 'object') return reply({error:'Invalid webhook payload'},400)
    const event = captureEvent(payload,id)
    if (!event) {
      const monitored = ['payment_link.paid','payment_link.expired','payment_link.cancelled','refund.processed'].includes(payload.event)
      const reference = payload.payload?.payment_link?.entity?.reference_id
      if (monitored && (isUuid(reference) || payload.event==='refund.processed')) return reply({error:'Unexpected transaction payload'},422)
      return reply({received:true})
    }
    const { error } = await system.rpc('studio_gateway_event',event)
    if (error) {
      console.error('Studio webhook requires reconciliation',id,error.code)
      return reply({error:'Payment could not be reconciled'},500)
    }
    return reply({received:true})
  }
  const authorization = request.headers.get('authorization')
  if (!authorization?.startsWith('Bearer ')) return reply({error:'Sign in to continue'},401)
  const client = createClient(origin,anon,{global:{headers:{Authorization:authorization}},auth:options})
  const {data:{user}} = await client.auth.getUser()
  if (!user) return reply({error:'Sign in to continue'},401)
  const payload = await request.json().catch(()=>null)
  const keyId = Deno.env.get('STUDIO_RAZORPAY_KEY_ID')
  const keySecret = Deno.env.get('STUDIO_RAZORPAY_KEY_SECRET')
  const returnOrigin = Deno.env.get('STUDIO_STOREFRONT_ORIGIN')
  let storefront: URL | undefined
  try { storefront = returnOrigin ? new URL(returnOrigin) : undefined } catch { storefront = undefined }
  const enabled = Deno.env.get('STUDIO_RAZORPAY_ENABLED')==='true' && Boolean(keyId && keySecret && hookSecret && storefront?.protocol==='https:' && !storefront.username && !storefront.password)
  if (payload?.action==='status') return reply({enabled})
  if (!enabled || !storefront) return reply({error:'Online payments are unavailable'},503)
  if (payload?.action!=='checkout' || !isUuid(payload.request_id) || !['advance','full'].includes(payload.intent)) {
    return reply({error:'Choose a Studio order and payment amount'},400)
  }
  const reserved = await system.rpc('studio_gateway_prepare',{target:payload.request_id,customer:user.id,intent:payload.intent})
  if (reserved.error || !reserved.data) return reply({error:'Unable to start checkout. Check your order or contact Studio support.'},409)
  const attempt = reserved.data
  if (!attempt.create && (attempt.purpose==='advance'?'advance':'full')!==payload.intent) {
    return reply({error:'An online payment is already open for a different amount. Refresh your order to resume it.'},409)
  }
  if (!attempt.create && attempt.checkout_url && Date.parse(attempt.expires_at)>Date.now()) return reply({url:attempt.checkout_url})
  const callback = new URL(`/account/custom-orders/${payload.request_id}`,storefront.origin)
  callback.searchParams.set('payment','returned')
  const authorizationHeader = `Basic ${btoa(`${keyId}:${keySecret}`)}`
  const gateway = (resource: string, init?: RequestInit) => fetch(`https://api.razorpay.com/v1/${resource}`,{
    ...init,signal:AbortSignal.timeout(12000),headers:{'Content-Type':'application/json',Authorization:authorizationHeader},
  })
  try {
    let link
    if (attempt.create) {
      const response = await gateway('payment_links',{
        method:'POST',body:JSON.stringify({amount:attempt.amount_paise,currency:'INR',accept_partial:false,reference_id:attempt.id,
          description:'Factory1800 Custom Studio',expire_by:Math.floor(new Date(attempt.expires_at).getTime()/1000),
          callback_url:callback.toString(),callback_method:'get',notify:{email:false,sms:false},reminder_enable:false}),
      })
      if (!response.ok) throw new Error('Gateway did not create a payment link')
      link = await response.json()
    } else {
      if (Date.now()-Date.parse(attempt.created_at)<30_000) return reply({error:'Payment link creation is in progress. Try again shortly.'},409)
      const response = await gateway(`payment_links?reference_id=${encodeURIComponent(attempt.id)}`)
      if (!response.ok) throw new Error('Payment link could not be checked')
      const collection = await response.json()
      if (!Array.isArray(collection.payment_links)) throw new Error('Unexpected payment link list')
      link = collection.payment_links.find((item:{reference_id:string})=>item.reference_id===attempt.id)
      if (!link) {
        if (Date.parse(attempt.expires_at)<Date.now()) {
          const released=await system.rpc('studio_gateway_abandon',{target:attempt.id})
          if (released.error) throw released.error
        }
        return reply({error:'No payment link was recovered. Try again after the previous reservation expires or contact Studio support.'},409)
      }
    }
    if (link.reference_id!==attempt.id || link.amount!==attempt.amount_paise || link.currency!=='INR') {
      throw new Error('Gateway did not return a matching payment link')
    }
    if (['expired','cancelled','paid'].includes(link.status)) {
      const paymentId = link.payments?.[0]?.payment_id
      let captured
      if (link.status==='paid') {
        if (typeof paymentId!=='string' || !/^pay_[a-zA-Z0-9]+$/.test(paymentId)) throw new Error('Captured payment reference unavailable')
        const payment = await gateway(`payments/${paymentId}`)
        if (!payment.ok) throw new Error('Captured payment could not be verified')
        captured=await payment.json()
        if (captured.id!==paymentId||captured.status!=='captured'||captured.amount!==link.amount||captured.currency!=='INR'||
            (link.order_id&&captured.order_id!==link.order_id)) throw new Error('Captured payment did not match')
      }
      const reconciled=await system.rpc('studio_gateway_event',{
        event_id:`reconcile:${link.id}:${link.status}`,event_type:captured?'captured':link.status,attempt:attempt.id,provider_order:link.id,
        transaction_ref:captured?.id??null,amount:captured?.amount??null,currency:captured?.currency??null,
      })
      if (reconciled.error) throw reconciled.error
      return reply({error:captured?'Payment verified. Refresh the order to see your balance.':'Previous link closed. Try again to start a fresh payment.'},409)
    }
    if (link.status!=='created') throw new Error('Unexpected payment link state')
    const saved = await system.rpc('studio_gateway_bind',{target:attempt.id,provider_order:link.id,checkout:link.short_url})
    if (saved.error) throw saved.error
    return reply({url:link.short_url})
  } catch {
    console.error('Studio payment link awaiting reconciliation',attempt.id)
    return reply({error:'The payment link could not be confirmed. Contact Studio support before trying another payment.'},502)
  }
})

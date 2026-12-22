import { apiVersion, authenticatedEvent, cashfreeAdapter, normalizeOrder, normalizeRefund, sandboxConfig } from './cashfree.ts'

const values:Record<string,string>={
  CASHFREE_ENVIRONMENT:'sandbox',CASHFREE_SANDBOX_ENABLED:'true',CASHFREE_ONLINE_ENABLED:'true',
  CASHFREE_API_VERSION:apiVersion,CASHFREE_APP_ID:'fixture-app',CASHFREE_SECRET_KEY:'fixture-secret',
  CASHFREE_RETURN_URL:'https://store.example.test/payment/return',
  CASHFREE_NOTIFY_URL:'https://edge.example.test/functions/v1/cashfree-webhook',
}
const config=sandboxConfig(name=>values[name])!
function equal(actual:unknown,expected:unknown) {
  if(actual!==expected)throw new Error(`Expected ${String(expected)}, received ${String(actual)}`)
}
const uuid='00000000-0000-4000-8000-000000000001'
const merchant='F18_00000000000040008000000000000001'

Deno.test('provider configuration is disabled or segregated when invalid',()=>{
  equal(config.online,true)
  equal(config.refunds,false)
  for(const [variable,bad] of [
    ['CASHFREE_ENVIRONMENT','production'],['CASHFREE_API_VERSION','2023-08-01'],['CASHFREE_SECRET_KEY',''],
    ['CASHFREE_NOTIFY_URL','http://edge.example.test/cashfree-webhook'],['CASHFREE_SANDBOX_ENABLED','false'],
  ]) equal(sandboxConfig(name=>name===variable?bad:values[name]),null)
})

Deno.test('create submits exact INR terms and recovers a timed-out order by its stable reference',async()=>{
  let calls=0
  let marked=false
  const remote={order_id:merchant,cf_order_id:'2345',order_amount:'121.09',order_currency:'INR',order_status:'ACTIVE'}
  const provider=cashfreeAdapter(config,async(url,init)=>{
    calls++
    equal(new URL(String(url)).origin,'https://sandbox.cashfree.com')
    equal(new Headers(init?.headers).get('x-api-version'),apiVersion)
    if(calls===1)return new Response(null,{status:404})
    if(init?.method==='POST'){
      equal(marked,true)
      equal(new Headers(init.headers).get('x-idempotency-key'),uuid)
      const body=JSON.parse(String(init.body))
      equal(body.order_id,merchant)
      equal(body.order_amount,121.09)
      equal(body.order_currency,'INR')
      equal(new URL(body.order_meta.return_url).searchParams.get('id'),uuid)
      throw new TypeError('Mock provider reply lost after commit')
    }
    equal(String(url).endsWith('/orders/'+merchant),true)
    return Response.json(remote)
  })
  const intent={order_id:uuid,merchant_id:merchant,provider_id:null,state:'pending',expires_at:new Date(Date.now()+900000).toISOString(),
    amount:12109,currency:'INR',buyer:uuid,phone:'9876543210'}
  const order=await provider.ensure(intent,()=>{marked=true;return Promise.resolve()})
  equal(normalizeOrder(order).amount_paise,12109)
  await provider.ensure(intent,()=>{throw new Error('Existing provider order must be reused')})
  equal(calls,4)
})

Deno.test('a POST refund response cannot establish completion and recovery reuses the same refund ID',async()=>{
  let reads=0
  let writes=0
  let guards=0
  const refundId='R'+uuid.replaceAll('-','')
  const refund={order_id:merchant,refund_id:refundId,cf_payment_id:'PAY1',cf_refund_id:'RF1',
    refund_amount:'30.25',refund_currency:'INR',refund_status:'SUCCESS'}
  const provider=cashfreeAdapter(config,async(url,init)=>{
    if(init?.method==='POST'){
      writes++
      equal(guards,1)
      equal(new Headers(init.headers).get('x-idempotency-key'),uuid)
      equal(JSON.parse(String(init.body)).refund_id,refundId)
      equal(JSON.parse(String(init.body)).refund_amount,30.25)
      return Response.json(refund)
    }
    equal(String(url).endsWith('/refunds/'+refundId),true)
    reads++
    if(reads===1)return new Response(null,{status:404})
    return Response.json({...refund,refund_status:reads===2?'PENDING':'SUCCESS'})
  })
  const guard=()=>{guards++;return Promise.resolve()}
  equal(normalizeRefund(await provider.settleRefund(merchant,uuid,3025,true,guard)).status,'PENDING')
  equal(normalizeRefund(await provider.settleRefund(merchant,uuid,3025,true,guard)).status,'SUCCESS')
  equal(writes,1)
  equal(guards,1)
})

Deno.test('webhook authentication binds the exact raw bytes, timestamp and delivery version',async()=>{
  const now=1780000000000
  const encoder=new TextEncoder()
  const body='{"type":"PAYMENT_SUCCESS_WEBHOOK","data":{"order":{"order_id":"ORDER-1"},"payment":{"cf_payment_id":"PAY1","payment_amount":100.00}}}'
  const key=await crypto.subtle.importKey('raw',encoder.encode(config.secret),{name:'HMAC',hash:'SHA-256'},false,['sign'])
  const mac=await crypto.subtle.sign('HMAC',key,encoder.encode(String(now)+body))
  const headers=new Headers({'x-webhook-timestamp':String(now),'x-webhook-version':apiVersion,
    'x-webhook-signature':btoa(String.fromCharCode(...new Uint8Array(mac))),'x-idempotency-key':'fixture-delivery-id'})
  const raw=encoder.encode(body)
  const event=await authenticatedEvent(raw,headers,config.secret,now)
  equal(event&&!event.ignored&&event.eventId,'PAYMENT_SUCCESS_WEBHOOK:PAY1:fixture-delivery-id')
  equal(await authenticatedEvent(encoder.encode(body.replace('100.00','100')),headers,config.secret,now),null)
  equal(await authenticatedEvent(raw,headers,'wrong-fixture-secret',now),null)
  equal(await authenticatedEvent(raw,headers,config.secret,now+73*60*60_000),null)
  equal(await authenticatedEvent(raw,headers,config.secret,now-6*60_000),null)
  headers.delete('x-webhook-version')
  equal(await authenticatedEvent(raw,headers,config.secret,now),null)
})

Deno.test('merchant settlement summaries retain signed adjustments, fees and bank status',async()=>{
  const fixture={cf_settlement_id:'10123',status:'SUCCESS',settlement_utr:'FIXTUREUTR',
    settlement_processed_on:'2026-01-20T09:15:22+05:30',payment_amount:1000,amount_settled:'869.95',
    pg_service_charge:20,pg_service_tax:3.60,settlement_charge:5.16,settlement_tax:1.29,adjustment:-100,
    split_service_charge:0,split_service_tax:0,vendor_commission:0}
  const provider=cashfreeAdapter(config,(url,init)=>{
    equal(String(url),'https://sandbox.cashfree.com/pg/settlements')
    const body=JSON.parse(String(init?.body))
    equal(body.pagination.cursor,null)
    equal(body.pagination.limit,25)
    equal(body.filters.start_date,'2026-01-19T00:00:00Z')
    return Promise.resolve(Response.json({cursor:null,data:[fixture]}))
  })
  const result=await provider.getSettlements('2026-01-19T00:00:00Z','2026-01-21T00:00:00Z',null)
  equal(result.next,null)
  equal(result.entries[0].net_paise,86995)
  equal(result.entries[0].gateway_tax_paise,360)
  equal(result.entries[0].adjustment_paise,-10000)
})

Deno.test('a rejected capture check prevents any refund POST',async()=>{
  const requests:string[]=[]
  const provider=cashfreeAdapter(config,(_url,init)=>{
    requests.push(init?.method??'GET')
    return Promise.resolve(new Response(null,{status:404}))
  })
  const hold=new Error('Finance review is required')
  try {
    await provider.settleRefund(merchant,uuid,3025,true,()=>Promise.reject(hold))
    throw new Error('Expected the finance hold')
  } catch(error) {
    equal(error,hold)
  }
  equal(requests.join(','),'GET')
})

import { apiVersion } from '../_shared/cashfree.ts'

Deno.test('Edge webhook rejects invalid signatures and commits verified deliveries exactly once',async()=>{
  const originalServe=Deno.serve
  const originalFetch=globalThis.fetch
  const env:Record<string,string>={
    CASHFREE_ENVIRONMENT:'sandbox',CASHFREE_SANDBOX_ENABLED:'true',CASHFREE_API_VERSION:apiVersion,
    CASHFREE_APP_ID:'mock-app',CASHFREE_SECRET_KEY:'mock-webhook-secret',
    CASHFREE_RETURN_URL:'https://store.example.test/payment/return',
    CASHFREE_NOTIFY_URL:'https://project.example.test/functions/v1/cashfree-webhook',
    SUPABASE_URL:'https://project.example.test',SUPABASE_ANON_KEY:'mock-browser-key',
    SUPABASE_SERVICE_ROLE_KEY:'mock-service-key',
  }
  const originalEnv=Object.fromEntries(Object.keys(env).map(name=>[name,Deno.env.get(name)]))
  let handler:Deno.ServeHandler|undefined
  let deliveries=0
  let verifications=0
  let finished=false
  let attemptsReady=false
  for(const [name,value] of Object.entries(env))Deno.env.set(name,value)
  Deno.serve=((callback:Deno.ServeHandler)=>{handler=callback}) as typeof Deno.serve
  globalThis.fetch=async(input,init)=>{
    const url=new URL(input instanceof Request?input.url:String(input))
    if(url.host==='sandbox.cashfree.com'){
      if(url.pathname.endsWith('/payments'))return Response.json(attemptsReady?[{
        order_id:'FIXTURE-ORDER',cf_payment_id:'FIXTURE-PAY',payment_status:'SUCCESS',payment_currency:'INR',
        payment_amount:101.25,is_captured:true,
      }]:[])
      return Response.json({order_id:'FIXTURE-ORDER',cf_order_id:'REMOTE-ORDER',order_amount:101.25,
        order_currency:'INR',order_status:'PAID'})
    }
    if(url.host!=='project.example.test')throw new Error('Unexpected fixture URL')
    const endpoint=url.pathname.split('/').at(-1)
    if(endpoint==='cashfree_receive_event'){
      const args=JSON.parse(String(init?.body))
      if(args.finished){
        finished=true
        return Response.json(false)
      }
      deliveries++
      return Response.json(finished)
    }
    if(endpoint==='cashfree_intents')return Response.json({order_id:'fixture-local-id'})
    if(endpoint==='cashfree_verify_order'){
      verifications++
      const args=JSON.parse(String(init?.body))
      if(args.attempts[0]?.amount_paise!==10125)throw new Error('Expected provider confirmation in paise')
      return Response.json('paid')
    }
    throw new Error('Unexpected fixture operation')
  }
  try {
    await import('./index.ts')
    if(!handler)throw new Error('Webhook entry point did not register')
    const callback=handler as (request:Request)=>Response|Promise<Response>
    const encoder=new TextEncoder()
    const stamp=String(Date.now())
    const body=JSON.stringify({type:'PAYMENT_SUCCESS_WEBHOOK',
      data:{order:{order_id:'FIXTURE-ORDER'},payment:{cf_payment_id:'FIXTURE-PAY'}}})
    const key=await crypto.subtle.importKey('raw',encoder.encode(env.CASHFREE_SECRET_KEY),{name:'HMAC',hash:'SHA-256'},false,['sign'])
    const signed=await crypto.subtle.sign('HMAC',key,encoder.encode(stamp+body))
    const signature=btoa(String.fromCharCode(...new Uint8Array(signed)))
    const request=(value:string)=>new Request(env.CASHFREE_NOTIFY_URL,{method:'POST',body,headers:{
      'x-webhook-version':apiVersion,'x-webhook-timestamp':stamp,'x-webhook-signature':value,
      'x-idempotency-key':'fixture-delivery-001',
    }})
    if((await callback(request('abcd'))).status!==401||deliveries!==0)throw new Error('Invalid delivery was accepted')
    if((await callback(request(signature))).status!==503||finished)throw new Error('Missing provider evidence acknowledged too early')
    attemptsReady=true
    if((await callback(request(signature))).status!==204||!finished)throw new Error('Verified delivery not acknowledged')
    if((await callback(request(signature))).status!==204||Number(verifications)!==1||Number(deliveries)!==3)
      throw new Error('Duplicate delivery repeated verification')
  } finally {
    Deno.serve=originalServe
    globalThis.fetch=originalFetch
    for(const [name,value] of Object.entries(originalEnv)){
      if(value===undefined)Deno.env.delete(name)
      else Deno.env.set(name,value)
    }
  }
})

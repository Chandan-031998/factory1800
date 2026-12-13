import { createClient } from 'npm:@supabase/supabase-js@2.120.0'

type Delivery = {id:string;lease:string;email:string;title:string;body:string;data?:{customisation_request_id?:string;vendor_id?:string;audience?:string;notification_type?:string;marketplace_order?:boolean}}

function destination(data: Delivery['data']) {
  if (data?.notification_type==='order.confirmed') return '/account'
  const id = data?.customisation_request_id
  if (data?.audience==='vendor') return '/seller/custom-orders'
  if (data?.audience==='admin') return id ? `/admin/custom-studio/requests/${id}` : '/admin/custom-studio'
  return id ? `/account/custom-orders/${id}` : '/account?tab=custom-orders'
}

Deno.serve(async request => {
  if (request.method!=='POST') return new Response(null,{status:405})
  const runner = Deno.env.get('STUDIO_EMAIL_RUNNER_SECRET')
  const token = request.headers.get('authorization')
  if (!runner || token!==`Bearer ${runner}`) return new Response(null,{status:401})
  const origin = Deno.env.get('SUPABASE_URL'), key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  const relay = Deno.env.get('STUDIO_EMAIL_RELAY_URL'), relayToken = Deno.env.get('STUDIO_EMAIL_RELAY_TOKEN')
  const storefront = Deno.env.get('STUDIO_STOREFRONT_ORIGIN')
  if (!origin || !key || !relay?.startsWith('https://') || !relayToken || !storefront?.startsWith('https://')) {
    return Response.json({error:'Email relay is unconfigured'},{status:503})
  }
  const admin = createClient(origin,key,{auth:{persistSession:false,autoRefreshToken:false}})
  const identity = await admin.from('website_settings').select('value').eq('key','business_identity').single()
  if (identity.error || !identity.data?.value) return Response.json({error:'Business identity unavailable'},{status:503})
  const business = identity.data.value
  const constitution = business.constitution === 'One Person Company (OPC) Private Limited' ? 'One Person Company' : business.constitution
  const signature = [business.brand_name, business.parent_brand && 'A Venture of '+business.parent_brand, business.legal_name,
    constitution && '('+constitution+')', business.registered_office, business.gstin && 'GSTIN '+business.gstin,
    business.cin && 'CIN '+business.cin, business.support_email, business.support_mobile].filter(Boolean).join('\n')
  const {data,error} = await admin.rpc('studio_email_claim')
  if (error || !Array.isArray(data)) return Response.json({error:'Email queue unavailable'},{status:503})
  const finish = async (item:Delivery) => {
    let delivered=false
    try {
      const response = await fetch(relay,{
        method:'POST',signal:AbortSignal.timeout(8000),redirect:'error',
        headers:{'Content-Type':'application/json',Authorization:`Bearer ${relayToken}`,'Idempotency-Key':item.id},
        body:JSON.stringify({to:item.email,subject:item.title,text:`${item.body}\n\n${new URL(destination(item.data),storefront)}\n\n${item.data?.marketplace_order ? business.brand_name : signature}`}),
      })
      delivered=response.ok
    } catch { /* the queue retains the attempt for retry */ }
    const result=await admin.rpc('studio_email_finish',{target:item.id,token:item.lease,delivered})
    return delivered&&!result.error
  }
  const results=await Promise.all((data as Delivery[]).map(finish))
  return Response.json({attempted:results.length,sent:results.filter(Boolean).length})
})

import { CashfreeError, cashfreeAdapter, normalizeOrder, record } from '../_shared/cashfree.ts'
import { clients, config, loadIntent, reconcile, reconcileRefund, value } from '../_shared/cashfree-server.ts'

const cors={
  'Access-Control-Allow-Origin':'*',
  'Access-Control-Allow-Headers':'authorization, x-client-info, apikey, content-type, idempotency-key',
  'Access-Control-Allow-Methods':'POST, OPTIONS',
}
const reply=(body:unknown,status=200)=>Response.json(body,{status,headers:{...cors,'Cache-Control':'no-store'}})
const uuid=(value:unknown)=>{
  if(typeof value!=='string'||!/^[a-f\d]{8}-(?:[a-f\d]{4}-){3}[a-f\d]{12}$/i.test(value))throw new CashfreeError(400)
  return value
}

Deno.serve(async request=>{
  if(request.method==='OPTIONS')return new Response(null,{status:204,headers:cors})
  if(request.method!=='POST')return reply({error:'Method not allowed'},405)
  try {
    const authorization=request.headers.get('Authorization')
    if(!authorization)throw new CashfreeError(401)
    const {admin,caller}=clients(authorization)
    const {data,error}=await caller.auth.getUser()
    if(error||!data.user)throw new CashfreeError(401)
    const input=record(await request.json())
    const settings=value(await admin.from('cashfree_settings').select('enabled,refund_enabled').eq('singleton',true).single())
    const runtime=config()
    if(input.action==='capabilities')return reply({online:runtime?.online===true&&settings?.enabled===true&&
      (input.method==null||value(await admin.rpc('cashfree_checkout_eligible',{buyer:data.user.id,method:String(input.method)}))===true),
      refunds:runtime?.refunds===true&&settings?.refund_enabled===true,settlements:runtime?.settlements===true})
    if(input.action==='status') {
      const state=value(await caller.rpc('my_cashfree_payment',{target:uuid(input.id)}))
      if(!state)throw new CashfreeError(404)
      return reply(state)
    }
    if(!runtime)throw new CashfreeError(503)
    const provider=cashfreeAdapter(runtime)
    const finance=['admin-refresh','refund','refund-retry','reconcile','reconcile-settlements'].includes(String(input.action))
    if(finance&&!value(await caller.rpc('cashfree_finance_authorized')))throw new CashfreeError(403)
    if(input.action==='reconcile-settlements'){
      if(!runtime.settlements)throw new CashfreeError(403)
      const from=Date.parse(String(input.from??''))
      const to=Date.parse(String(input.to??''))
      const cursor=input.cursor??null
      if(!Number.isFinite(from)||!Number.isFinite(to)||from>=to||to-from>31*86400000||
        (cursor!==null&&(typeof cursor!=='string'||cursor.length>4000)))throw new CashfreeError(400)
      const page=await provider.getSettlements(new Date(from).toISOString(),new Date(to).toISOString(),cursor)
      const count=value(await admin.rpc('cashfree_record_settlements',{entries:page.entries}))
      return reply({count,next:page.next})
    }
    if(input.action==='reconcile'){
      // An authenticated AAL2 finance operator or approved job can run bounded reconciliation.
      const pending=value(await admin.from('cashfree_intents').select('merchant_id,state').in('state',['pending','exception'])
        .order('last_checked_at',{nullsFirst:true}).limit(4))??[]
      const refunds=value(await admin.from('cashfree_refund_requests').select('id').in('state',['requested','processing'])
        .order('updated_at').limit(4))??[]
      const results=await Promise.allSettled([
        ...pending.map(intent=>reconcile(admin,provider,intent.merchant_id)),
        ...refunds.map(refund=>reconcileRefund(admin,provider,refund.id,false)),
      ])
      return reply({checked:results.length,errors:results.filter(result=>result.status==='rejected').length})
    }
    if(input.action==='refund-retry'){
      if(!runtime.refunds||!settings?.refund_enabled)throw new CashfreeError(403)
      const id=uuid(input.id)
      return reply({id,state:await reconcileRefund(admin,provider,id,true)})
    }
    if(input.action==='refund') {
      if(!runtime.refunds||!settings?.refund_enabled)throw new CashfreeError(403)
      const requestId=value(await caller.rpc('cashfree_reserve_refund',{target:uuid(input.id),
        case_id:input.return_id==null?null:uuid(input.return_id),operation_id:uuid(input.operation),amount:input.amount_paise}))
      return reply({id:requestId,state:await reconcileRefund(admin,provider,requestId,true)})
    }
    let id:string
    if(input.action==='start'){
      if(!runtime.online||!settings?.enabled)throw new CashfreeError(403)
      const key=uuid(request.headers.get('Idempotency-Key'))
      id=value(await admin.rpc('cashfree_start_checkout',{buyer:data.user.id,request_key:key,input:record(input.checkout)}))
    } else id=uuid(input.id)
    const intent=await loadIntent(admin,id,finance?undefined:data.user.id)
    if(input.action==='admin-refresh'){
      const state=await reconcile(admin,provider,intent.merchant_id)
      const refunds=value(await admin.from('cashfree_refund_requests').select('id').eq('order_id',id)
        .in('state',['requested','processing']).limit(4))??[]
      await Promise.allSettled(refunds.map(refund=>reconcileRefund(admin,provider,refund.id,false)))
      return reply({id,state})
    }
    if(input.action==='cancel'){
      if(intent.state!=='pending')throw new CashfreeError(409)
      await provider.terminate(intent.merchant_id).catch(()=>undefined)
      await reconcile(admin,provider,intent.merchant_id)
    } else if(input.action==='refresh'){
      if(intent.state!=='cancelled_refunded')await reconcile(admin,provider,intent.merchant_id)
    } else if(input.action==='start'||input.action==='resume') {
      if(!runtime.online||!settings?.enabled)throw new CashfreeError(403)
      if(intent.state==='pending'){
        try {
          const remote=await provider.ensure(intent,async()=>value(await admin.rpc('cashfree_mark_provider_create',{target:intent.order_id})))
          const normalized=normalizeOrder(remote)
          const state=await reconcile(admin,provider,intent.merchant_id,remote)
          if(state==='pending'&&normalized.status==='ACTIVE'&&normalized.amount_paise===intent.amount
            &&normalized.currency===intent.currency&&(!intent.provider_id||intent.provider_id===normalized.provider_id)
            &&Date.parse(intent.expires_at)>Date.now()&&typeof remote.payment_session_id==='string'
            &&/^session_[\w=-]{10,1000}$/.test(remote.payment_session_id)){
            return reply({id,state,payment_session_id:remote.payment_session_id,mode:'sandbox'})
          }
        } catch(error) {
          if(!(error instanceof CashfreeError))throw error
          const status=value(await caller.rpc('my_cashfree_payment',{target:id}))
          return reply({...record(status),retry_required:true})
        }
      }
    } else throw new CashfreeError(400)
    return reply(value(await caller.rpc('my_cashfree_payment',{target:id})))
  } catch(error) {
    if(error instanceof SyntaxError)return reply({error:'Invalid payment request.'},400)
    const status=error instanceof CashfreeError?error.status:503
    return reply({error:status===401?'Sign in to continue.':status===403?'This payment operation is unavailable.':
      status===404?'Payment order unavailable.':status===422?'Delivery is unavailable for this city, state and PIN.':status===409?'The order or quote changed. Refresh before trying again.':
      'Payment could not be confirmed. Open your order to check the latest status.'},status>=500?503:status)
  }
})

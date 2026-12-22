import { createClient } from 'npm:@supabase/supabase-js@2'
import { CashfreeError, cashfreeAdapter, normalizeOrder, normalizeRefund, sandboxConfig, type LocalIntent } from './cashfree.ts'

export const config=()=>sandboxConfig(name=>Deno.env.get(name))

export function clients(authorization?:string) {
  const url=Deno.env.get('SUPABASE_URL')
  const publicKey=Deno.env.get('SUPABASE_ANON_KEY')
  const privateKey=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  if(!url||!publicKey||!privateKey)throw new CashfreeError(503)
  const auth={persistSession:false,autoRefreshToken:false}
  return {
    admin:createClient(url,privateKey,{auth}),
    caller:createClient(url,publicKey,{auth,global:{headers:authorization?{Authorization:authorization}:{}}}),
  }
}
export type Admin=ReturnType<typeof clients>['admin']
export type Provider=ReturnType<typeof cashfreeAdapter>

export function value<T>(result:{data:T;error:{code?:string}|null}):T {
  if(result.error)throw new CashfreeError(result.error.code==='42501'?403:result.error.code==='PT409'?409:result.error.code==='PT422'?422:400)
  return result.data
}

export async function loadIntent(admin:Admin,id:string,owner?:string):Promise<LocalIntent> {
  const i=value(await admin.from('cashfree_intents').select('order_id,merchant_id,provider_id,state').eq('order_id',id).maybeSingle())
  if(!i)throw new CashfreeError(404)
  const o=value(await admin.from('orders').select('user_id,expires_at,total_paise,currency,phone').eq('id',id).maybeSingle())
  if(!o||(owner&&o.user_id!==owner))throw new CashfreeError(404)
  return {...i,expires_at:o.expires_at,amount:o.total_paise,currency:o.currency,buyer:o.user_id,phone:o.phone??''}
}

export async function reconcile(admin:Admin,provider:Provider,merchant:string,known?:Record<string,unknown>,
  event?:{providerPayment:string;type:string}) {
  const order=known??await provider.getOrder(merchant).catch(async error=>{
    if(error instanceof CashfreeError&&error.status===404)return null
    throw error
  })
  if(!order){
    if(event)throw new CashfreeError(503)
    return value(await admin.rpc('cashfree_note_missing_provider',{merchant}))
  }
  const remote=normalizeOrder(order)
  if(remote.merchant_id!==merchant)throw new CashfreeError(502)
  const attempts=await provider.getPayments(merchant)
  if(event&&!attempts.some(attempt=>attempt.id===event.providerPayment&&
    (event.type!=='PAYMENT_SUCCESS_WEBHOOK'||(attempt.status==='SUCCESS'&&attempt.captured))))throw new CashfreeError(503)
  return value(await admin.rpc('cashfree_verify_order',{merchant,remote,attempts}))
}

export async function reconcileRefund(admin:Admin,provider:Provider,id:string,submit:boolean) {
  const row=value(await admin.from('cashfree_refund_requests').select('order_id,amount_paise,state').eq('id',id).maybeSingle())
  if(!row)throw new CashfreeError(404)
  if(['succeeded','rejected'].includes(row.state))return row.state
  const intent=await loadIntent(admin,row.order_id)
  const remote=normalizeRefund(await provider.settleRefund(intent.merchant_id,id,row.amount_paise,submit,async()=>{
    // An existing provider refund remains readable. A new POST requires a fresh order snapshot.
    const order=await provider.getOrder(intent.merchant_id)
    if(await reconcile(admin,provider,intent.merchant_id,order)!=='paid')throw new CashfreeError(409)
    value(await admin.rpc('cashfree_assert_refund_submission',{target:id}))
  }))
  return value(await admin.rpc('cashfree_verify_refund',{target:id,remote}))
}

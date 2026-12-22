export const apiVersion='2026-01-01'
const base='https://sandbox.cashfree.com/pg'
type RecordValue=Record<string,unknown>
type Fetcher=typeof fetch

export class CashfreeError extends Error {
  constructor(readonly status:number) {super('Cashfree could not confirm the operation.')}
}

export function record(value:unknown):RecordValue {
  if (!value||typeof value!=='object'||Array.isArray(value)) throw new CashfreeError(502)
  return value as RecordValue
}

function identifier(value:unknown):string {
  const id=typeof value==='number'&&Number.isSafeInteger(value)?String(value):value
  if(typeof id!=='string'||!/^[A-Za-z0-9_-]{1,120}$/.test(id)) throw new CashfreeError(502)
  return id
}

export function paise(value:unknown) {
  if(typeof value!=='number'&&typeof value!=='string') throw new CashfreeError(502)
  const match=/^(\d{1,10})(?:\.(\d{1,2}))?$/.exec(String(value))
  if(!match) throw new CashfreeError(502)
  const amount=Number(match[1])*100+Number((match[2]??'').padEnd(2,'0'))
  if(amount>2147483647) throw new CashfreeError(502)
  return amount
}

function toRupees(amount:number) {
  if(!Number.isSafeInteger(amount)||amount<1) throw new CashfreeError(400)
  return Number((amount/100).toFixed(2))
}

export function sandboxConfig(read:(name:string)=>string|undefined) {
  if(read('CASHFREE_ENVIRONMENT')!=='sandbox'||read('CASHFREE_SANDBOX_ENABLED')!=='true'
    ||read('CASHFREE_API_VERSION')!==apiVersion) return null
  const credentials={appId:read('CASHFREE_APP_ID'),secret:read('CASHFREE_SECRET_KEY')}
  const returned=safeEndpoint(read('CASHFREE_RETURN_URL'))
  const notify=safeEndpoint(read('CASHFREE_NOTIFY_URL'))
  if(!credentials.appId||!credentials.secret||!returned||!notify||returned.pathname!=='/payment/return'
    ||!notify.pathname.endsWith('/cashfree-webhook')) return null
  return {
    appId:credentials.appId,secret:credentials.secret,returned,notify,
    online:read('CASHFREE_ONLINE_ENABLED')==='true',
    refunds:read('CASHFREE_REFUNDS_ENABLED')==='true',
    settlements:read('CASHFREE_SETTLEMENTS_ENABLED')==='true',
  }
}

function safeEndpoint(value:string|undefined) {
  try {
    const url=new URL(value??'')
    return url.protocol==='https:'&&!url.username&&!url.password&&!url.hash&&!url.search?url:null
  } catch { return null }
}

export type LocalIntent={
  order_id:string;merchant_id:string;provider_id:string|null;state:string;expires_at:string;
  amount:number;currency:string;buyer:string;phone:string
}
type ProviderConfig=NonNullable<ReturnType<typeof sandboxConfig>>

export function cashfreeAdapter(config:ProviderConfig,request:Fetcher=fetch) {
  async function api(route:string,method='GET',body?:RecordValue,key?:string):Promise<unknown> {
    const response=await request(base+route,{
      method,redirect:'error',signal:AbortSignal.timeout(6500),
      headers:{'x-api-version':apiVersion,'x-client-id':config.appId,'x-client-secret':config.secret,
        'content-type':'application/json',...(key?{'x-idempotency-key':key}:{})},
      ...(body?{body:JSON.stringify(body)}:{}),
    }).catch(()=>{throw new CashfreeError(503)})
    if(!response.ok) throw new CashfreeError(response.status)
    return response.json().catch(()=>{throw new CashfreeError(502)})
  }
  const orderPath=(merchant:string)=>'/orders/'+identifier(merchant)
  const getOrder=async(merchant:string)=>record(await api(orderPath(merchant)))
  const getPayments=async(merchant:string)=>{
    const data=await api(orderPath(merchant)+'/payments')
    if(!Array.isArray(data)||data.length>100) throw new CashfreeError(502)
    return data.map(normalizeAttempt)
  }
  async function ensure(intent:LocalIntent,beforeCreate:()=>Promise<unknown>) {
    try { return await getOrder(intent.merchant_id) }
    catch(error) { if(!(error instanceof CashfreeError)||error.status!==404) throw error }
    if(intent.provider_id||intent.state!=='pending'||Date.parse(intent.expires_at)<=Date.now()+60_000) throw new CashfreeError(409)
    const returned=new URL(config.returned)
    returned.searchParams.set('id',intent.order_id)
    returned.searchParams.set('returned','1')
    const phone=intent.phone.replace(/\D/g,'')
    if(!/^(?:91)?[6-9][0-9]{9}$/.test(phone)) throw new CashfreeError(400)
    await beforeCreate()
    try {
      return record(await api('/orders','POST',{
        order_id:intent.merchant_id,order_amount:toRupees(intent.amount),order_currency:intent.currency,
        order_expiry_time:new Date(intent.expires_at).toISOString(),
        customer_details:{customer_id:intent.buyer,customer_phone:phone.slice(-10)},
        order_meta:{return_url:returned.href,notify_url:config.notify.href},
      },intent.order_id))
    } catch(error) {
      // The provider may have committed the request before the reply was lost.
      if(!(error instanceof CashfreeError)||![409,429,500,502,503,504].includes(error.status)) throw error
      return getOrder(intent.merchant_id)
    }
  }
  async function settleRefund(merchant:string,id:string,amount:number,submit:boolean,beforeSubmit?:()=>Promise<void>) {
    const refundId='R'+id.replaceAll('-','')
    const path=orderPath(merchant)+'/refunds'
    const retrieve=async()=>record(await api(path+'/'+identifier(refundId)))
    try { return await retrieve() }
    catch(error) { if(!submit||!(error instanceof CashfreeError)||error.status!==404) throw error }
    await beforeSubmit?.()
    try {
      await api(path,'POST',{refund_id:refundId,refund_amount:toRupees(amount)},id)
    } catch(error) {
      if(!(error instanceof CashfreeError)||![409,429,500,502,503,504].includes(error.status))throw error
    }
    // Creation acknowledges the request. Only an authenticated status read can complete it locally.
    return retrieve()
  }
  async function getSettlements(from:string,to:string,cursor:string|null){
    const response=record(await api('/settlements','POST',{
      pagination:{limit:25,cursor},filters:{start_date:from,end_date:to},
    }))
    if(!Array.isArray(response.data)||response.data.length>25||
      (response.cursor!==null&&(typeof response.cursor!=='string'||response.cursor.length>4000)))throw new CashfreeError(502)
    return {next:response.cursor,entries:response.data.map(normalizeSettlement)}
  }
  return {getOrder,getPayments,ensure,settleRefund,getSettlements,
    terminate:(merchant:string)=>api(orderPath(merchant),'PATCH',{order_status:'TERMINATED'})}
}

export function normalizeOrder(value:RecordValue) {
  return {merchant_id:identifier(value.order_id),provider_id:identifier(value.cf_order_id),
    environment:'sandbox',amount_paise:paise(value.order_amount),currency:value.order_currency,status:value.order_status}
}
function normalizeAttempt(input:unknown) {
  const value=record(input)
  const time=value.payment_completion_time??value.payment_time
  return {id:identifier(value.cf_payment_id),merchant_id:identifier(value.order_id),
    amount_paise:paise(value.payment_amount),currency:value.payment_currency,status:value.payment_status,
    captured:value.is_captured===true,observed_at:typeof time==='string'&&Number.isFinite(Date.parse(time))?time:null}
}
function settlementPaise(value:unknown){
  if(typeof value!=='number'&&typeof value!=='string')throw new CashfreeError(502)
  const unsigned=String(value).replace(/^-/,'')
  return String(value).startsWith('-')?-paise(unsigned):paise(unsigned)
}

function normalizeSettlement(input:unknown){
  const row=record(input)
  const processed=row.settlement_processed_on
  const settled=typeof processed==='string'&&Number.isFinite(Date.parse(processed))?processed:null
  if(typeof row.status!=='string'||!row.status||(row.status==='SUCCESS'&&!settled))throw new CashfreeError(502)
  return {
    id:identifier(row.cf_settlement_id),status:row.status,processed_at:settled,
    utr:row.settlement_utr?identifier(row.settlement_utr):null,
    gross_paise:settlementPaise(row.payment_amount),net_paise:settlementPaise(row.amount_settled),
    gateway_fee_paise:settlementPaise(row.pg_service_charge),gateway_tax_paise:settlementPaise(row.pg_service_tax),
    settlement_fee_paise:settlementPaise(row.settlement_charge),settlement_tax_paise:settlementPaise(row.settlement_tax),
    adjustment_paise:settlementPaise(row.adjustment),split_fee_paise:settlementPaise(row.split_service_charge),
    split_tax_paise:settlementPaise(row.split_service_tax),vendor_commission_paise:settlementPaise(row.vendor_commission),
  }
}
export function normalizeRefund(value:RecordValue) {
  return {merchant_id:identifier(value.order_id),refund_id:identifier(value.refund_id),
    provider_reference:identifier(value.cf_refund_id),payment_id:identifier(value.cf_payment_id),
    amount_paise:paise(value.refund_amount),currency:value.refund_currency,status:value.refund_status}
}

export async function authenticatedEvent(raw:Uint8Array<ArrayBuffer>,headers:Headers,secret:string,now=Date.now()) {
  const stamp=headers.get('x-webhook-timestamp')
  const signature=headers.get('x-webhook-signature')
  if(!stamp||!/^\d{13}$/.test(stamp)||(now-Number(stamp)>72*60*60_000||Number(stamp)-now>5*60_000)||!signature
    ||headers.get('x-webhook-version')!==apiVersion) return null
  const encoder=new TextEncoder()
  const prefix=encoder.encode(stamp)
  const signed=new Uint8Array(prefix.length+raw.length)
  signed.set(prefix);signed.set(raw,prefix.length)
  let decoded:Uint8Array<ArrayBuffer>
  try { decoded=Uint8Array.from(atob(signature),character=>character.charCodeAt(0)) } catch { return null }
  const key=await crypto.subtle.importKey('raw',encoder.encode(secret),{name:'HMAC',hash:'SHA-256'},false,['verify'])
  if(!await crypto.subtle.verify('HMAC',key,decoded,signed))return null
  const body=record(JSON.parse(new TextDecoder().decode(raw)))
  const data=record(body.data)
  const type=String(body.type??'')
  if(!['PAYMENT_SUCCESS_WEBHOOK','PAYMENT_FAILED_WEBHOOK','PAYMENT_USER_DROPPED_WEBHOOK'].includes(type))return {ignored:true} as const
  const order=record(data.order)
  const payment=record(data.payment)
  const merchant=identifier(order.order_id)
  const providerPayment=identifier(payment.cf_payment_id)
  const delivery=headers.get('x-idempotency-key')
  if(!delivery||!/^[A-Za-z0-9+/=_-]{8,150}$/.test(delivery)) throw new CashfreeError(400)
  return {ignored:false,type,merchant,providerPayment,eventId:`${type}:${providerPayment}:${delivery}`} as const
}

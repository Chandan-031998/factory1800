import { requireSupabase } from '../lib/supabase'
import type { Json } from '../types/database.types'
import { CheckoutConflict } from './orders'

type PayState='pending'|'paid'|'expired'|'exception'|'cancelled_refunded'
export type CashfreeStatus={
  id:string;order_number:string;status:string;payment_status:string;state:PayState;expires_at:string;amount_paise:number
  paid_paise:number|null;payment_reference:string|null;attempt_status:string|null
  refunds?:Array<{state:string;amount_paise:number;created_at:string}>
}
type PaymentSession={id:string;state:PayState;mode?:'sandbox';payment_session_id?:string;retry_required?:boolean}

export async function cashfreeAction<T>(body:Record<string,unknown>,key?:string):Promise<T> {
  const {data,error}=await requireSupabase().functions.invoke('cashfree-checkout',{body,headers:key?{'Idempotency-Key':key}:undefined})
  if(error){
    if(error.context instanceof Response){
      const payload=await error.context.json().catch(()=>null)
      if(key&&error.context.status===409)throw new CheckoutConflict()
      if(typeof payload?.error==='string')throw new Error(payload.error)
    }
    throw new Error('Online payment is currently unavailable.')
  }
  return data as T
}

export const cashfree={
  capabilities:(method?:string)=>cashfreeAction<{online:boolean;refunds:boolean;settlements?:boolean}>({action:'capabilities',method}),
  start:(checkout:Json,key:string)=>cashfreeAction<PaymentSession>({action:'start',checkout},key),
  status:(id:string)=>cashfreeAction<CashfreeStatus>({action:'status',id}),
  refresh:(id:string)=>cashfreeAction<CashfreeStatus>({action:'refresh',id}),
  cancel:(id:string)=>cashfreeAction<CashfreeStatus>({action:'cancel',id}),
  resume:(id:string)=>cashfreeAction<PaymentSession>({action:'resume',id}),
}

type Sdk=()=>{checkout:(options:{paymentSessionId:string;redirectTarget:'_self'})=>Promise<unknown>}
type SdkWindow=Window&{Cashfree?:(config:{mode:'sandbox'})=>ReturnType<Sdk>}
let pendingSdk:Promise<void>|undefined

async function loadSdk() {
  const app=window as SdkWindow
  if(app.Cashfree)return
  if(!pendingSdk)pendingSdk=new Promise<void>((resolve,reject)=>{
    const script=document.createElement('script')
    script.src='https://sdk.cashfree.com/js/v3/cashfree.js'
    script.async=true
    script.onload=()=>resolve()
    script.onerror=()=>{script.remove();reject(new Error('Could not open Cashfree. Please try again.'))}
    document.head.appendChild(script)
  }).catch(error=>{pendingSdk=undefined;throw error})
  await pendingSdk
}
export async function openCashfree(payment:PaymentSession) {
  if(payment.mode!=='sandbox'||!payment.payment_session_id)throw new Error('The payment session is not ready. Check payment status and retry.')
  await loadSdk()
  const sdk=(window as SdkWindow).Cashfree
  if(!sdk)throw new Error('Cashfree Checkout did not load.')
  await sdk({mode:'sandbox'}).checkout({paymentSessionId:payment.payment_session_id,redirectTarget:'_self'})
}

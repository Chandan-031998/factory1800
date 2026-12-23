import { requireSupabase } from '../lib/supabase'
import type { CartQuote } from './cart'

export type DeliveryWindow={starts_at:string;ends_at:string}
export type DeliveryPromise=DeliveryWindow&{lane_id:string}

export function formatDeliveryWindow(window:DeliveryWindow) {
  const start=new Date(window.starts_at)
  const end=new Date(window.ends_at)
  const date=new Intl.DateTimeFormat('en-IN',{timeZone:'Asia/Kolkata',weekday:'short',day:'numeric',month:'short',year:'numeric'})
  const time=new Intl.DateTimeFormat('en-IN',{timeZone:'Asia/Kolkata',hour:'numeric',minute:'2-digit'})
  return `${date.format(start)} · ${time.format(start)}–${time.format(end)} IST`
}

export function isTodayDelivery(window:DeliveryWindow, now=new Date()) {
  const date=new Intl.DateTimeFormat('en-IN',{timeZone:'Asia/Kolkata',year:'numeric',month:'numeric',day:'numeric'})
  return date.format(now)===date.format(new Date(window.starts_at))
}

export const sameDay={
  async checkout(method:string,destination:{city:string;state:string;postal_code:string},coupon?:string,bundle?:string|null) {
    const {data,error}=await requireSupabase().rpc('core_hd2_checkout_offer',{method,destination,coupon:coupon?.trim()||null,bundle:bundle??null})
    if(error)throw error
    return data as (CartQuote&{delivery_promise:DeliveryPromise})|null
  },
  async estimate(variant:string,quantity:number,pin:string) {
    const {data,error}=await requireSupabase().rpc('core_hd2_product_estimate',{variant,quantity,pin})
    if(error)throw error
    return data as DeliveryWindow|null
  },
}

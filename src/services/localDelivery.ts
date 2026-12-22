import { requireSupabase } from '../lib/supabase'
import type { Json } from '../types/database.types'

export type DeliveryPartnerOption={
  id:string;name:string;city:string;charge_paise:number;days_min:number;days_max:number;pickup_location?:string|null;priority?:string;kind?:string|null
}
export type DeliveryPartner=DeliveryPartnerOption&{
  state:string;contact_person:string;phone:string;email:string|null;office_address:string;pins:string[]
  partner_kind?:string|null;suspended_at?:string|null;delivery_type:string;tracking_website:string|null;active:boolean;remarks:string;created_at:string;updated_at:string
}
type PartnerPage={rows:DeliveryPartner[];count:number}
function value<T>(response:{data:unknown;error:{message:string}|null}):T {
  if(response.error)throw new Error(response.error.message)
  return response.data as T
}

export const localDelivery={
  async list(search:string,status:string,page:number){
    return value<PartnerPage>(await requireSupabase().rpc('core_delivery_partner_admin',{search,status,page}))
  },
  async save(change:Json){
    return value<DeliveryPartner>(await requireSupabase().rpc('core_delivery_partner_admin',{change}))
  },
  async holds(){
    return value<{forward:number;reverse:number}>(await requireSupabase().rpc('core_historical_delivery_holds'))
  },
  async available(method:string,city:string,region:string,pin:string,payment:string){
    return value<boolean>(await requireSupabase().rpc('core_delivery_checkout',{method,city,region,pin,payment}))
  },
  async codEnabled(){
    return value<boolean>(await requireSupabase().rpc('core_storefront_cod_enabled'))
  },
  async partners(target:string){
    return value<DeliveryPartnerOption[]>(await requireSupabase().rpc('core_delivery_partners_for_order',{target}))
  },
  async returnOptions(target:string){
    return value<Array<{id:string;name:string}>>(await requireSupabase().rpc('core_delivery_return_options',{target}))
  },
  async scheduleReturn(target:string,partner:string,reference:string,pickup_at:string){
    value(await requireSupabase().rpc('core_schedule_local_return',{target,partner,reference,pickup_at}))
  },
  async inspect(target:string,item:string,inspection:Json){
    value(await requireSupabase().rpc('core_inspect_returned_parcel',{target,item,inspection}))
  },
}

import { requireSupabase } from '../lib/supabase'
import type { Json } from '../types/database.types'

export const fulfilmentNames: Record<string, string> = {
  pending: 'New orders',
  confirmed: 'Confirmed',
  processing: 'Preparing your order',
  preparing: 'Preparing',
  awaiting_inspection: 'Awaiting quality inspection',
  inspection_failed: 'Inspection failed',
  ready_to_pack: 'Ready to pack',
  packed: 'Packed',
  ready_for_dispatch: 'Ready for dispatch',
  ready_for_handover: 'Ready for handover',
  handed_over: 'Shipped',
  picked_up: 'Picked up, awaiting transit',
  in_transit: 'In transit',
  out_for_delivery: 'Out for delivery',
  shipped: 'Shipped',
  delivered: 'Delivered',
  cancelled: 'Cancelled',
  return_requested: 'Return processing',
  created: 'Shipment created',
  delivery_exception: 'Delivery exception',
  delivery_delayed: 'Delivery delayed',
  delivery_failed: 'Delivery failed',
  returned_to_origin: 'Returned to warehouse',
  returned_to_warehouse: 'Returned to warehouse',
}

export function fulfilmentLabel(value: string) {
  return fulfilmentNames[value] ?? value.replaceAll('_', ' ')
}

type Line = {item_id:string;active:number;cancelled:number;packed:number;dispatched:number;picked:number;issue:string|null;qc:string}
type Shipment = {id:string;manual_status:string;provider:string;tracking_number:string;tracking_url:string|null;
  estimated_delivery_date:string|null;shipped_at?:string|null;delivered_at?:string|null}
type LocalDeliveryDetails={
  partner_id:string;partner_reference:string|null;pickup_location:string;delivery_city:string;delivery_pin:string;
  charge_paise:number;milestone:string;internal_remarks:string;public_update:string|null;updated_at:string;updated_by:string
}
type Package = {
  id:string; package_type:string; grams:number; length_mm:number; width_mm:number; height_mm:number
  voided_at:string|null;packed_at:string
  items:Array<{item_id:string;quantity:number}>
  shipment:Shipment|null
  local_delivery?:LocalDeliveryDetails|null
  historical_booking?:boolean;historical_hold?:boolean
}
type Event = {
  operation_id:string;action:string;occurred_at:string;previous_state:string;new_state:string;actor_id:string
  details:Record<string,Json|undefined>
}
export type FulfilmentState = {stage:string;lines:Line[];packages:Package[];events:Event[]}
export type ReconciliationHistory = {historical:true;events:Event[]}
export type PublicPackage = {
  id:string;courier:string;tracking_number:string|null;tracking_url:string|null;status:string;estimated:string|null
  shipped_at?:string|null;delivered_at?:string|null;partner_reference?:string|null;latest_update?:string|null;updated_at?:string|null
  external_awb?:string|null;latest_update_source?:'partner'|'staff';timeline?:Array<{status:string;recorded_at:string;message:string|null;source?:'partner'|'staff'}>
  items:Array<{product:string;variant:string|null;quantity:number}>
}
export type ShippingMethod = {
  code:string;name:string;charge_paise:number;free_threshold_paise:number|null;is_active:boolean;estimated_days_min:number;estimated_days_max:number
  pins:Array<{pin:string;cod_enabled:boolean}>
}
type ShippingSettings = {enabled:boolean;cod_enabled:boolean;products:string[];methods:ShippingMethod[]}
export type ReturnOption = {id:string;product:string;variant:string|null;available:number}
export type ReturnLine = {id:string;product:string;variant:string|null;quantity:number;disposition:string|null;refund_cap_paise:number}

export const coreFulfilment = {
  async myProgress(targets:string[]) {
    const {data,error}=await requireSupabase().rpc('my_core_order_progress',{targets})
    if(error) throw new Error(error.message)
    return data as Record<string,{stage:string;can_cancel:boolean}>
  },
  async state(target:string) {
    const {data,error}=await requireSupabase().rpc('core_fulfilment_state',{target})
    if(error) throw new Error(error.message)
    return data as unknown as FulfilmentState|ReconciliationHistory|null
  },
  async stages(targets:string[]) {
    if (!targets.length) return {}
    const {data,error}=await requireSupabase().rpc('core_fulfilment_stages',{targets})
    if(error) throw new Error(error.message)
    return data as Record<string,string>
  },
  async operation(target:string,operation:string,action_name:string,payload:Json) {
    const {data,error}=await requireSupabase().rpc('core_fulfilment_operation',{target,operation,action_name,payload})
    if(error) throw new Error(error.message)
    return data
  },
  async settings(change?:Json) {
    const {data,error}=await requireSupabase().rpc('core_shipping_settings',change ? {p_change:change} : {})
    if(error) throw new Error(error.message)
    return data as unknown as ShippingSettings
  },
  async returnOptions(target:string) {
    const {data,error}=await requireSupabase().rpc('core_return_options',{target})
    if(error) throw new Error(error.message)
    return data as unknown as ReturnOption[]|null
  },
  async returnCase(target:string) {
    const {data,error}=await requireSupabase().rpc('core_return_case',{target})
    if(error) throw new Error(error.message)
    return data as unknown as ReturnLine[]|null
  },
  async disposition(target:string,item:string,operation:string,decision:string,note:string) {
    const {error}=await requireSupabase().rpc('core_return_disposition',{target,item,operation,decision,note})
    if(error) throw new Error(error.message)
  },
}

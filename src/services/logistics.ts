import {requireSupabase} from '../lib/supabase'
import type {Database,Json} from '../types/database.types'

export type LogisticsFilters = Database['public']['Functions']['core_logistics_read']['Args']
export type LogisticsRow = {
  id:string;order_id:string;order_number:string;customer:string|null;city:string|null;state:string|null;pin:string|null;
  delivery_method:string;shipping_paise:number;package_id:string|null;shipment_id:string|null;tracking_number:string|null;
  partner:string|null;partner_id:string|null;partner_reference:string|null;estimated_delivery_date:string|null;
  assignment_response?:string|null;pickup_availability?:string|null;pickup_acknowledged_at?:string|null;assignment_updated_at?:string|null;
  charge_paise:number|null;packaging_paise:number|null;open_exception:boolean;activity_at:string;shipped_at:string|null;delivered_at:string|null;milestone:string
}
export type PartnerAssignmentHistory={
  id:string;partner:string;response:string;decline_reason:string|null;instructions:string;availability:string|null;
  assigned_by:string|null;assigned_at:string;updated_at:string;pickup_at:string|null;pickup_acknowledged_at:string|null;
  superseded_at:string|null;updates:{operation:string;action:string;actor:string;occurred_at:string;request:{details:{note?:string}}}[]
}
type Values=Record<string,number>|null
type Picker={id:string;name:string}
type PartnerPerformance={partner_id:string|null;name:string;total:number;delivered:number;unsuccessful:number}
export type LogisticsResult={rows:LogisticsRow[];count:number;metrics:Record<string,number>;active_partners:number;partners:Picker[];cities:string[];
  charts:{city:Values;status:Values;day:Values;month:Values;expenses:Values;partners:PartnerPerformance[]}|null}
export type Rate={id:string;method_code:string;city:string;state:string;pin:string;minimum_grams:number;charge_paise:number;
  free_threshold_paise:number|null;active:boolean}
export type Preferences={default_method:string|null;tracking_prefix:string;default_packaging_paise:number;
  require_delivery_evidence:boolean;require_handover_evidence:boolean}
export type ReverseRecord={courier?:string;tracking_url?:string;charge_paise?:number;note?:string;receipt_path?:string;collection_path?:string}
export type Origin={method_code:string;name:string;city:string;state:string}
export type Cover={id:string;method_code:string;partner_id:string;city:string;state:string;area:string;pin:string;
  priority:'primary'|'backup';capability:'local'|'intercity'|'interstate';days_min:number;days_max:number;prepaid:boolean;active:boolean}
export type LogisticsPartner=Picker&{kind:string|null;version:string;suspended:boolean;active:boolean}
export type LogisticsConfig={origins:Origin[];coverage:Cover[];partners:LogisticsPartner[]}
export type Booking={awb:string;tracking_url:string|null;booked_on:string;estimated:string;actual_charge_paise:number;packaging_paise:number;cancelled_at:string|null;cancellation_note:string|null}
export type ShipmentEvidence={id:string;kind:string;object_path:string;created_at:string}
export type DeliveryException={id:string;reason:string;note:string;customer_message:string|null;retry_on:string|null;actor:string;created_at:string;resolved_at:string|null}
export type ShipmentOperations={booking:Booking|null;courier:boolean;shipped:boolean;costs:{pickup_at:string|null;packaging_paise:number|null;
  actual_partner_paise:number|null;failed_delivery_paise:number|null;note:string|null}|null;evidence:ShipmentEvidence[];exceptions:DeliveryException[]}
export type Settlement={id:string;partner_id:string;partner:string;reference:string;cycle:string;period_from:string;period_to:string;status:string;
  rider_extras?:{kind:string;amount_paise:number;note:string}[];
  total_paise:number;paid_paise:number;payments:{reference:string;amount_paise:number;recorded_at:string}[]|null}
export type PayableShipment={id:string;kind:'parcel'|'return';tracking_number:string|null;order_number:string;amount_paise:number;payable_date:string}
export type Settlements={batches:Settlement[];pending:number}

function result<T>({data,error}:{data:unknown;error:{message:string}|null}) {
  if(error)throw new Error(error.message)
  return data as T
}

export function rupeesToPaise(input:FormDataEntryValue|null,signed=false) {
  const text=String(input??'').trim()
  if(!/^-?\d+(?:\.\d{1,2})?$/.test(text)||(!signed&&text.startsWith('-')))throw new Error('Enter an amount in rupees with up to two decimal places.')
  const [whole,fraction='']=text.replace(/^-/,'').split('.')
  const absolute=Number(whole)*100+Number(fraction.padEnd(2,'0'))
  if(!Number.isSafeInteger(absolute)||absolute>2147483647)throw new Error('Amount exceeds the supported limit.')
  return text.startsWith('-')?-absolute:absolute
}

export type LogisticsPerformance={partner:string;delivered:number;returned:number;average_delivery_seconds:number|null;timed_deliveries:number}

export const logistics={
  async performance(from_day?:string,to_day?:string,partner?:string) {
    return result<LogisticsPerformance[]>(await requireSupabase().rpc('core_lp4_admin_performance',{from_day,to_day,partner}))
  },
  async assignmentHistory(shipment:string) {
    return result<PartnerAssignmentHistory[]>(await requireSupabase().rpc('core_lp2_admin_history',{target:shipment}))
  },
  async read(filters:LogisticsFilters) {
    const data=result<LogisticsResult>(await requireSupabase().rpc('core_logistics_read',filters))
    return {...data,rows:data.rows.map(row=>({...row,id:row.shipment_id??row.package_id??row.order_id}))}
  },
  async partnerDocuments(target:string,change?:Json) {
    return result<ShipmentEvidence[]>(await requireSupabase().rpc('core_logistics_partner_document',change?{target,change}:{target}))
  },
  async addMethod(method:string) {
    result(await requireSupabase().rpc('core_logistics_add_method',{method}))
  },
  async preferences(change?:Json) {
    return result<Preferences>(await requireSupabase().rpc('core_logistics_preferences_admin',change?{change}:{}))
  },
  async reverse(target:string,change?:Json) {
    return result<ReverseRecord>(await requireSupabase().rpc('core_logistics_reverse_admin',change?{target,change}:{target}))
  },
  async rates(change?:Json) {
    return result<Rate[]>(await requireSupabase().rpc('core_logistics_rate_admin',change?{change}:{}))
  },
  async config<T=LogisticsConfig>(action='read',details:Json={}) {
    return result<T>(await requireSupabase().rpc('core_logistics_config',{action,details}))
  },
  async shipment(target:string,action='read',details:Json={}) {
    return result<ShipmentOperations>(await requireSupabase().rpc('core_logistics_shipment',{target,action,details}))
  },
  async finance<T=Settlements>(action='read',details:Json={}) {
    return result<T>(await requireSupabase().rpc('core_logistics_finance',{action,details}))
  },
  async evidence(target:string,kind:string,file:File,userId:string) {
    const path=`${userId}/${target}/${crypto.randomUUID()}`
    const {error}=await requireSupabase().storage.from('logistics-evidence').upload(path,file)
    if(error)throw new Error(error.message)
    return this.shipment(target,'evidence',{kind,object_path:path})
  },
}

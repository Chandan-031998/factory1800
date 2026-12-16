import { requireSupabase } from '../../lib/supabase'
import type { Json } from '../../types/database.types'
import { hasReferenceSignature, referenceFileType } from '../custom-studio/files'

export const manufacturingKey = ['studio-manufacturing'] as const
export const sellerStudioPath = '/seller/custom-orders'
export const manufacturingBucket = 'customisation-manufacturing'
export const stages = [
  ['order_confirmed','Order confirmed'],['material_procurement','Material procurement'],['design_preparation','Design preparation'],
  ['manufacturing','Manufacturing'],['stitching','Stitching'],['embroidery','Embroidery'],['finishing','Finishing'],
  ['quality_inspection','Quality inspection'],['packaging','Packaging'],['ready_for_dispatch','Ready for dispatch'],
  ['shipped','Shipped'],['delivered','Delivered'],['completed','Completed'],
] as const
export const requiredStages = ['order_confirmed','manufacturing','ready_for_dispatch','shipped','delivered','completed']
export const inspections = [
  ['condition','Product condition'],['material','Material verification'],['colour','Colour verification'],['design','Design matching'],
  ['measurements','Measurement verification'],['finishing','Finishing quality'],['quantity','Quantity verification'],
] as const

export type Asset = { id: string; object_path: string; filename: string; mime_type: string; bucket?: string; uploaded?: boolean; uploader_id?: string }
export type VendorAccount = { id:string; name:string; role:'owner'|'member' }
export type Capability = {
  vendor_id:string; business_profile:string; capabilities:string[]; materials:string[]; services:string[]
  minimum_quantity:number; production_days:number; monthly_capacity:number; available:boolean; supports_fulfilment:boolean
  approval_status:'pending'|'approved'|'rejected'; review_note:string|null; categories:string[]; files:Asset[]
}
export type VendorChoice = { id:string; name:string; vendor_status?:string; capabilities:Capability }
export type CategoryChoice = { id:string; label:string; stages?:string[]; inspection_required?:boolean }
export type Bid = { id:string; version:number; items:Record<'manufacturing'|'material'|'customisation',number>; total_paise:number
  production_days:number; minimum_quantity:number; valid_until:string; estimated_completion_on?:string; terms:string; created_at:string }
export type Address = { recipient:string; phone:string; address:string; city:string; state:string; pin:string }
export type Shipment = { courier:string|null; tracking_number:string|null; tracking_url:string|null; dispatched_on:string|null
  estimated_delivery:string|null; delivered_on:string|null; dispatch_address?:Address|null }
export type Settlement = { id:string; agreed_paise:number; additional_paise:number; advance_paise:number; payable_paise:number
  paid_paise:number; outstanding_paise:number; status:string
  payments:{ id:string; amount_paise:number; kind:string; reference:string; recorded_at:string }[] }
export type Update = { id:string; kind:string; stage:string; body:string; review_status:string; requested_date:string|null
  amount_paise:number|null; review_note:string|null; created_by:string; created_at:string; files:Asset[] }
export type Inspection = { id:string; status:string; checks:Record<string,string>; defects:string; notes:string
  review_note:string|null; reviewed_at:string|null; created_by:string; created_at:string; files:Asset[] }
export type Production = { id:string; status:string; stage:string; stages:string[]; fulfilment_mode:'factory'|'vendor'; released_at:string|null
  planned_delivery_date:string|null; inspection_required:boolean; updates:Update[]; inspections:Inspection[]
  shipment:Shipment|null; settlement:Settlement|null }
export type Assignment = { id:string; request_id:string; vendor_id:string; vendor_name:string; status:string; instructions:string; quote_deadline:string
  information_request:string|null; vendor_response:string|null; vendor_fulfilment:boolean; supports_fulfilment:boolean; capacity:number
  previous_completed:number; previous_on_time:number; previous_measured:number
  request:{reference:string; product_name:string; category:string; subcategory:string|null; quantity:number; required_delivery:string|null; closed:boolean}
  measurements:{sizing_method:string; unit:string|null; standard_size:string|null; values:Record<string,Json>|null}|null
  quotes:Bid[]; files:Asset[]; production:Production|null }
export type Portal = {capabilities:Capability|null; categories:CategoryChoice[]; assignments:Assignment[]}
export type AdminManufacturing = {mode?:'internal'|'vendor'; vendors:VendorChoice[]; categories?:CategoryChoice[]; assignments?:Assignment[];production?:Production|null}
export type CustomerShipping = {stage:string;planned_delivery_date:string|null;shipment: Shipment|null}

function unwrap<T>(result: {data:unknown;error:{message:string}|null}) {
  if (result.error) throw new Error(result.error.message)
  return result.data as T
}

export const manufacturing = {
  async accounts() { return unwrap<VendorAccount[]>(await requireSupabase().rpc('studio_vendor_accounts')) },
  async portal(target:string) { return unwrap<Portal>(await requireSupabase().rpc('studio_vendor_portal',{target})) },
  async admin(target?:string) { return unwrap<AdminManufacturing>(await requireSupabase().rpc('studio_manufacturing_admin',{target})) },
  async shipping(target:string) { return unwrap<CustomerShipping|null>(await requireSupabase().rpc('studio_customer_shipping',{target})) },
  async track(reference:string) {
    const result = await requireSupabase().from('customisation_requests').select('id').eq('reference',reference).maybeSingle()
    const request = unwrap<{id:string}|null>(result)
    if (!request) throw new Error('Custom order unavailable for this account.')
    return manufacturing.shipping(request.id)
  },
  async capability(target:string,payload:Json) { unwrap(await requireSupabase().rpc('studio_capability_save',{target,payload})) },
  async review(target:string,approved:boolean,note:string) { unwrap(await requireSupabase().rpc('studio_capability_review',{target,approved,note})) },
  async template(target:string,plan:string[],inspect:boolean) { unwrap(await requireSupabase().rpc('studio_production_template_save',{target,plan,inspect})) },
  async selectAgreedSupplier(target:string,assignment:string,agreed_supply_paise:number,production_days:number,agreement:string) {
    unwrap(await requireSupabase().rpc('admin_select_studio_agreed_supplier',{target,assignment,agreed_supply_paise,production_days,agreement}))
  },
  async assignment(target:string,operation:string,payload:Json={}) {
    return unwrap<{id:string|null}>(await requireSupabase().rpc('studio_assignment_action',{target,operation,payload}))
  },
  async production(target:string,operation:string,payload:Json={}) {
    return unwrap<{id:string|null;stage:string}>(await requireSupabase().rpc('studio_production_action',{target,operation,payload}))
  },
  async signed(file:Asset,download=false) {
    return unwrap<{signedUrl:string}>(await requireSupabase().storage.from(file.bucket??manufacturingBucket)
      .createSignedUrl(file.object_path,60,download?{download:file.filename}:undefined)).signedUrl
  },
  async remove(file:Asset) {
    unwrap(await requireSupabase().storage.from(manufacturingBucket).remove([file.object_path]))
    unwrap(await requireSupabase().rpc('studio_manufacturing_file_remove',{target:file.id}))
  },
  async upload(parent:'portfolio'|'progress'|'inspection',target:string,file:File) {
    const mime=referenceFileType(file)
    if (!mime?.startsWith('image/') || !file.size || file.size>10*1024*1024 || !await hasReferenceSignature(file,mime)) {
      throw new Error('Choose a verified JPEG, PNG or WebP image up to 10 MB.')
    }
    const reserve=unwrap<Asset>(await requireSupabase().rpc('studio_manufacturing_file_reserve',
      {parent,target,payload:{filename:file.name,mime,bytes:file.size}}))
    const result=await requireSupabase().storage.from(manufacturingBucket).upload(reserve.object_path,file,{contentType:mime,upsert:false})
    if (result.error) {
      await manufacturing.remove(reserve).catch(()=>undefined)
      throw new Error(result.error.message)
    }
    return {...reserve,uploaded:true}
  },
}

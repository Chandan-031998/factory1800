import { requireSupabase } from '../lib/supabase'
import type { Json } from '../types/database.types'

export type CatalogAssignment = {
  id: string
  product_id: string
  vendor_id: string
  vendor_name: string
  supply_price_paise: number
  proposed_price_paise: number | null
  preparation_days: number
  customization_available: boolean
  confirmed_at: string | null
  created_at: string
  ended_at: string | null
  notes: string | null
  vendor_notes?: string | null
  end_reason?: string | null
}

export type AssignmentInput = {
  product_id: string
  expected_assignment_id: string | null
  supply_price_paise: number
  preparation_days: number
  customization_available: boolean
  notes: string
  vendor_notes?: string
  replacement_reason?: string
}

export type Allocation = {
  id: string
  vendor_name: string
  status: string
  earnings: number
  can_consolidate: boolean
  items: {id:string; catalog_order_item_id:string; image_path:string|null; name:string; variant:string; quantity:number; supply_price_paise:number; status:string}[]
}

export type SettlementStatement = {
  id:string
  status:string
  gross:number
  payable:number
  payment_reference:string|null
  orders:{id:string;reference:string;amount:number;delivered_at:string}[]
}

export type VendorPickup = {
  parent_id: string
  invoice_number: string | null
  invoice_path: string | null
  pickup_address: string | null
  shipment: null | {
    pickup_scheduled_at: string | null
    picked_up_at: string | null
    package_details: string | null
    inspection_result: 'passed' | 'failed' | null
    awb_number: string | null
    inspection_photos: string[] | null
  }
}

function result<T>({data,error}:{data:T;error:{message:string}|null}) {
  if (error) throw new Error(error.message)
  return data
}

export const catalogVendors = {
  async reviewPrice(assignment:string,proposal:number,approved:boolean) {
    result(await requireSupabase().rpc('admin_review_catalog_supply_price',{assignment,proposal,approved}))
  },
  async recordVendorInvoice(target:string,invoice_number:string,attachment:string,correction_reason?:string) {
    result(await requireSupabase().rpc('admin_record_catalog_vendor_invoice',{target,invoice_number,attachment,correction_reason}))
  },
  async consolidate(parent:string,fulfilments:string[],payload:Json) {
    result(await requireSupabase().rpc('admin_dispatch_consolidated_catalog_order',{parent,fulfilments,payload}))
  },
  async returnPickup(target:string,operation:string,carrier?:string,tracking_reference?:string,pickup_at?:string) {
    result(await requireSupabase().rpc('admin_catalog_return_pickup',{target,operation,carrier,tracking_reference,pickup_at}))
  },
  async state(ids: string[]) {
    return result(await requireSupabase().rpc('admin_catalog_assignment_state',{product_ids:ids})) as unknown as CatalogAssignment[]
  },
  async choices(ids: string[], search: string) {
    return result(await requireSupabase().rpc('admin_catalog_vendor_choices',{product_ids:ids,search})) ?? []
  },
  async vendors() {
    return result(await requireSupabase().rpc('admin_catalog_assignment_vendors')) ?? []
  },
  async filter(mode:string,supplier:string|null,search:string,publication:string,page_number:number) {
    return result(await requireSupabase().rpc('admin_catalog_assignment_filter',{mode,supplier,search,publication,page_number})) as unknown as {ids:string[];count:number}
  },
  async save(supplier:string,assignments:AssignmentInput[]) {
    result(await requireSupabase().rpc('admin_save_catalog_assignments',{supplier,assignments}))
  },
  async remove(assignment:string,reason:string) {
    result(await requireSupabase().rpc('admin_end_catalog_assignment',{assignment,reason}))
  },
  async allocations(parent:string) {
    return result(await requireSupabase().rpc('admin_catalog_order_allocations',{parent})) as unknown as Allocation[]
  },
  async pickup(target:string) {
    return result(await requireSupabase().rpc('admin_catalog_vendor_pickup',{target})) as unknown as VendorPickup | null
  },
  async logistics(target:string,operation:string,payload:Json) {
    result(await requireSupabase().rpc('admin_catalog_vendor_logistics',{target,operation,payload}))
  },
  async operationalSummary() {
    return result(await requireSupabase().rpc('admin_catalog_operations_summary')) as Record<string,number>
  },
  async recordCod(target:string,receipt:string) {
    result(await requireSupabase().rpc('admin_record_catalog_cod_collection',{target,receipt}))
  },
  async cancelLine(target:string,reason:string) {
    result(await requireSupabase().rpc('admin_cancel_catalog_order_line',{target,reason}))
  },
  async buildSettlement(supplier:string,period_start:string,period_end:string) {
    return result(await requireSupabase().rpc('admin_build_catalog_vendor_settlement',{supplier,period_start,period_end}))
  },
  async statement(target:string) {
    return result(await requireSupabase().rpc('admin_catalog_settlement_statement',{target})) as unknown as SettlementStatement|null
  },
  async settlementStatus(target:string,next_status:string,reference?:string) {
    result(await requireSupabase().rpc('admin_catalog_vendor_settlement_state',{target,next_status,reference}))
  },
  async returnCases(target:string) {
    return result(await requireSupabase().rpc('admin_catalog_return_cases',{target})) as unknown as
      {id:string;status:string;vendor:string;product:string;response:string|null}[]
  },
  async recordRefund(target:string,amount_paise:number,refund_reference:string) {
    result(await requireSupabase().rpc('admin_record_catalog_refund',{target,amount_paise,refund_reference}))
  },
  async reassignLine(target:string,reason:string) {
    return result(await requireSupabase().rpc('admin_reassign_catalog_order_line',{target,reason}))
  },
  async remind(target:string) {
    result(await requireSupabase().rpc('catalog_vendor_order_message',{target,event:'reminder'}))
  },
  async expenses(target:string) {
    return result(await requireSupabase().from('catalog_order_expenses').select('*').eq('order_id',target))??[]
  },
  async saveExpenses(target:string,cost_basis:string,amounts:Record<string,number>) {
    result(await requireSupabase().rpc('admin_save_catalog_order_expenses',{target,cost_basis,amounts}))
  },
  async contribution(period_start:string,period_end:string,cost_basis:string) {
    return result(await requireSupabase().rpc('admin_catalog_contribution',{period_start,period_end,cost_basis})) as Record<string,number|null>
  },
  async settlementAdjustment(target:string,adjustment_type:string,signed_paise:number,reason:string,request_id:string) {
    result(await requireSupabase().rpc('admin_add_catalog_settlement_adjustment',{target,adjustment_type,signed_paise,reason,request_id}))
  },
  async transition(target:string,next_status:string,note?:string) {
    result(await requireSupabase().rpc('catalog_vendor_status_change',{target,next_status,note}))
  },
}

import { requireSupabase } from '../../lib/supabase'
import type { Json } from '../../types/database.types'

export const commerceKey = ['studio-commerce'] as const
export type Payment = {id:string; kind:'advance'|'full'|'balance'|'refund'; provider:string; amount_paise:number; reference:string; recorded_at:string}
export type ServiceRequest = {id:string;kind:'support'|'cancellation';status:string;body:string;response:string|null;created_at:string}
export type Cost = {id:string;category:string;amount_paise:number;reference:string;note:string}
export type CommerceDetail = {
  request_reference:string; order_reference:string|null; quote_id:string|null; product_image:string|null; billing_address:Record<string,string>|null; stage:string|null; status:string
  total_paise:number|null; tax_paise:number|null; advance_paise:number|null; advance_received_paise:number
  collected_paise:number; refunded_paise:number; balance_paise:number; ready_to_pay:boolean
  open_checkout?:{intent:'advance'|'full';amount_paise:number}|null; can_cancel:boolean; cancellation_policy:string; refund_policy:string; costs:Cost[]|null; payments:Payment[]
  service:ServiceRequest[]; timeline:{step:string;at:string}[]
}
export type StudioMetrics = {requests:number;quotations:number;designs:number;payment:number;active:number;completed:number}
export type Policy = {minimum_order_quantity:number;max_bytes:number;allowed_types:string[];cancellation_policy:string;refund_policy:string}
export type CommerceSettings = Policy & {email_notifications:boolean;cancellation_limit:string;vendor_balance_gate:string;
  templates:{event:string;title:string;body:string;enabled:boolean}[];
  categories:{id:string;label:string;advance_bps:number|null;design_review_mode:'mockup'|'specification'}[]}
export type SettlementExtra = {adjustments:{id:string;amount_paise:number;reference:string;reason:string;recorded_at:string}[];proofs:Record<string,string>|null}
export type ReportRow = Record<'order_value'|'collected'|'outstanding'|'discounts'|'refunds'|'vendor_payable'|'unpaid_vendor'|'vendor_paid'|
  'revenue'|'vendor_cost'|'manufacturing'|'materials'|'packaging'|'shipping'|'other'|'gross_profit',number> & {label:string;margin_pct:number|null}

function value<T>(result:{data:unknown;error:{message:string}|null}) {
  if (result.error) throw new Error(result.error.message)
  return result.data as T
}
async function invoke<T>(name:string,body:object) {
  const result=await requireSupabase().functions.invoke<T>(name,{body})
  if (result.error) {
    const response=Reflect.get(result.error,'context')
    const details=response instanceof Response ? await response.json().catch(()=>null) : null
    throw new Error(details?.error??result.error.message)
  }
  return result.data
}
export function download(file: Blob, filename: string) {
  const url=URL.createObjectURL(file)
  const link=document.createElement('a')
  link.href=url;link.download=filename;link.click()
  window.setTimeout(()=>URL.revokeObjectURL(url),1000)
}
export const studioCommerce = {
  async detail(target:string) { return value<CommerceDetail>(await requireSupabase().rpc('studio_commerce_detail',{target})) },
  async metrics() { return value<StudioMetrics>(await requireSupabase().rpc('studio_customer_metrics')) },
  async policy() { return value<Policy>(await requireSupabase().rpc('studio_public_commerce_settings')) },
  async lookup(reference:string) { return value<string|null>(await requireSupabase().rpc('studio_order_reference_lookup',{reference})) },
  async gateway() { return (await invoke<{enabled:boolean}>('studio-payments',{action:'status'}))?.enabled === true },
  async checkout(target:string,intent:'advance'|'full') {
    const result=await invoke<{url:string}>('studio-payments',{action:'checkout',request_id:target,intent})
    const url=new URL(result?.url??'')
    if (url.protocol!=='https:'||!['rzp.io','razorpay.com'].includes(url.hostname)||url.username||url.password) {
      throw new Error('The payment gateway returned an invalid checkout URL.')
    }
    window.location.assign(url.href)
  },
  async payment(target:string,operation:string,amount:number,reference:string,original?:string,remark?:string) {
    value(await requireSupabase().rpc('studio_record_payment',{target,operation,amount,reference,original,remark}))
  },
  async service(target:string,operation:string,body:string,service_id?:string) {
    value(await requireSupabase().rpc('studio_order_service',{target,operation,body,service_id}))
  },
  async billing(target:string,address:Record<string,string>) {
    value(await requireSupabase().rpc('studio_order_billing',{target,address}))
  },
  async cost(target:string,component:string,amount:number,reference:string,explanation:string) {
    value(await requireSupabase().rpc('studio_record_cost',{target,component,amount,reference,explanation}))
  },
  async vendorOutstanding(page_number:number) {
    return value<{request_id:string;order_reference:string;vendor:string;payable:number;paid:number;outstanding:number;status:string}[]>(
      await requireSupabase().rpc('studio_vendor_outstanding',{page_number}))
  },
  async report(first_day:string,last_day:string,report_group:string) {
    return value<ReportRow[]>(await requireSupabase().rpc('studio_financial_report',{first_day,last_day,report_group}))
  },
  async settings(payload?:Json) {
    return value<CommerceSettings>(await requireSupabase().rpc('studio_commerce_settings',{payload}))
  },
  async sendSpecification(target:string,design:string) {
    value(await requireSupabase().rpc('studio_send_specification',{target,design}))
  },
  async document(kind:'invoice'|'receipt'|'refund'|'settlement'|'storefront-receipt'|'storefront-refund',target:string,reference:string) {
    const pdf=await invoke<Blob>('studio-documents',{kind,target})
    if (!(pdf instanceof Blob) || pdf.type!=='application/pdf') throw new Error('The document service did not return a PDF.')
    download(pdf,`${kind}-${reference.replace(/[^\w-]/g,'')}.pdf`)
  },
  async settlementExtras(target:string) {
    return value<SettlementExtra>(await requireSupabase().rpc('studio_settlement_extras',{target}))
  },
  async settlementAdjust(payment:string,amount:number,reference:string,reason:string) {
    value(await requireSupabase().rpc('studio_settlement_adjust',{payment,amount,reference,reason}))
  },
  async uploadProof(payment:string,file:File) {
    const client=requireSupabase()
    const path=value<string>(await client.rpc('studio_settlement_proof',{payment}))
    value(await client.storage.from('customisation-settlement-proofs').upload(path,file,{contentType:file.type,upsert:false}))
  },
  async openProof(path:string) {
    const signed=value<{signedUrl:string}>(await requireSupabase().storage.from('customisation-settlement-proofs')
      .createSignedUrl(path,60,{download:true}))
    const link=document.createElement('a')
    link.href=signed.signedUrl;link.rel='noreferrer';link.click()
  },
  image(path:string) { return requireSupabase().storage.from('product-images').getPublicUrl(path).data.publicUrl },
}

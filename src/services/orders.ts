import type { PublicPackage } from './coreFulfilment'
import type { DeliveryWindow } from './sameDay'
import { newRequestId } from '../lib/requestId'
import type { Json } from '../types/database.types'
import { requireSupabase } from '../lib/supabase'

export type ShippingAddress = {
  recipient_name: string
  phone?: string
  line1: string
  line2?: string
  city: string
  state: string
  postal_code: string
  country_code: 'IN'
}

export class CheckoutConflict extends Error {
  constructor() {
    super('Checkout details changed. Review your updated order before placing it again.')
  }
}

export const orderService = {
  async create(values:{shippingAddress:ShippingAddress;billingAddress?:ShippingAddress|null;idempotencyKey:string;couponCode?:string;deliveryMethod?:string;bundleId?:string|null;checkoutTerms?:Json;shippingAddressId?:string|null}) {
    const { data, error } = await requireSupabase().functions.invoke('create-order',{headers:{'Idempotency-Key':values.idempotencyKey},body:{shipping_address:values.shippingAddress,billing_address:values.billingAddress??values.shippingAddress,coupon_code:values.couponCode??null,delivery_method:values.deliveryMethod??'standard',payment_method:'cod',bundle_id:values.bundleId??null,checkout_terms:values.checkoutTerms,shipping_address_id:values.shippingAddressId??null}})
    if (error) {
      if (error.context instanceof Response) {
        const response = await error.context.json().catch(() => null)
        if (response?.code === 'PT409') throw new CheckoutConflict()
        if (typeof response?.error === 'string') throw new Error(response.error)
      }
      throw error
    }
    if(data?.error)throw new Error(String(data.error))
    if (typeof data?.order_id !== 'string' || !/^[a-f\d]{8}-(?:[a-f\d]{4}-){3}[a-f\d]{12}$/i.test(data.order_id)) {
      throw new Error('The order reference is unavailable. Retry checkout to confirm the same order.')
    }
    return data.order_id as string
  },
  async recoverAttempt(userId: string, key: string) {
    const { data, error } = await requireSupabase().from('orders').select('id,order_number,payment_method')
      .eq('user_id',userId).eq('idempotency_key',key).maybeSingle()
    if (error) throw error
    return data
  },
  async listMine() {
    const client = requireSupabase()
    const { data: auth, error: authError } = await client.auth.getUser()
    if (authError || !auth.user) throw authError ?? new Error('Authentication required.')
    const { data, error } = await client.from('orders').select('*').eq('user_id',auth.user.id).order('created_at', { ascending: false })
    if (error) throw error
    return data
  },
  async getMine(id: string) {
    const client = requireSupabase()
    const { data: auth, error: authError } = await client.auth.getUser()
    if (authError || !auth.user) throw authError ?? new Error('Authentication required.')
    const { data, error } = await client.from('orders').select('*, order_items(*)').eq('user_id',auth.user.id).eq('id', id).single()
    if (error) throw error
    return data
  },
  async sellers(orderId: string) {
    const { data,error } = await requireSupabase().rpc('storefront_order_sellers',{ target:orderId })
    if (error) throw error
    return (data ?? []) as Array<{ name: string; storeName: string; gstin?: string }>
  },
  async cancel(orderId:string){const{error}=await requireSupabase().rpc('cancel_my_order',{p_order_id:orderId});if(error)throw error},
  async track(orderNumber:string) {
    const {data,error}=await requireSupabase().rpc('track_my_order',{p_order_number:orderNumber.trim().toUpperCase()})
    if(error) throw new Error(error.message)
    return data as unknown as StorefrontTracking & {order:DatabaseOrder}
  },
  async detail(target:string) {
    const {data,error}=await requireSupabase().rpc('my_storefront_order_detail',{target})
    if(error) throw new Error(error.message)
    return data as unknown as StorefrontOrderDetail
  },
  async requestReturn(values: { order_id: string; type:'return'|'exchange'; reason: string; details?: string;files?:File[];items?:Record<string,number> }) {
    const client=requireSupabase(),{data:user}=await client.auth.getUser();if(!user.user)throw new Error('Authentication required.')
    const paths:string[]=[];for(const file of values.files??[]){const safe=file.name.toLowerCase().replace(/[^a-z0-9.]+/g,'-'),path=`${user.user.id}/${newRequestId()}-${safe}`;const uploaded=await client.storage.from('return-attachments').upload(path,file);if(uploaded.error)throw uploaded.error;paths.push(path)}
    if (values.items) {
      const {data,error}=await client.rpc('core_request_item_return',{
        target:values.order_id,reason:values.reason,details:values.details??null,attachments:paths,items:values.items,
      })
      if(error) throw error
      return data
    }
    const { data, error } = await client.rpc('request_return',{p_order_id:values.order_id,p_type:values.type,p_reason:values.reason,p_details:values.details??null,p_attachments:paths})
    if (error) throw error
    return data
  },
  async invoice(orderId:string){const{data,error}=await requireSupabase().functions.invoke('generate-invoice',{body:{order_id:orderId}});if(error)throw error;if(data?.error)throw new Error(String(data.error));return String(data.url)},
  async listReturns() {
    const client = requireSupabase()
    const { data: auth, error: authError } = await client.auth.getUser()
    if (authError || !auth.user) throw authError ?? new Error('Authentication required.')
    const { data, error } = await client.from('return_requests').select('*').eq('user_id',auth.user.id).order('created_at', { ascending: false })
    if (error) throw error
    return data
  },
}

type DatabaseOrder={id:string;order_number:string;status:string;payment_status:string;total_paise:number;created_at:string;[key:string]:unknown}

export type StorefrontTracking = {
  delivery_promise?:DeliveryWindow
  history:Array<{to_status:string;created_at:string}>
  shipments:Array<{id:string;status:string;provider:string|null;tracking_url:string|null;tracking_number:string|null;estimated_delivery_date:string|null}>
  return_tracking?:Array<{reference:string|null;status:string;updates:Array<{at:string;message:string}>}>
  platform_stage?:string|null
  platform_packages?:PublicPackage[]
  vendor_shipments?:Array<{id:string;courier:string|null;tracking_number:string|null;tracking_url:string|null;status:string;expected_delivery_at:string|null}>
}

export function refreshStorefrontTracking(status:string,tracking:StorefrontTracking) {
  const activeReturn=tracking.return_tracking?.some(entry=>['requested','approved','received'].includes(entry.status))
  return activeReturn||!['delivered','cancelled','returned','refunded'].includes(status)?20_000:false
}

export type StorefrontOrderDetail = {
  id:string;number:string;status:string;created_at:string;shipping_address:ShippingAddress
  payment_method:string;payment_status:string;subtotal_paise:number;discount_paise:number
  tax_paise:number;shipping_paise:number;total_paise:number;can_cancel:boolean;can_request_return:boolean
  return_items:Array<{id:string;available:number}>|null;tracking:StorefrontTracking
  items:Array<{id:string;name:string;variant:string|null;sku:string;original_quantity:number;active_quantity:number;
    unit_price_paise:number;discount_paise:number;line_total_paise:number;image_path:string|null}>
}

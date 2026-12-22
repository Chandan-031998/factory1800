import { requireSupabase } from '../lib/supabase'
import type { Json } from '../types/database.types'
import type { CartItem } from '../types'
import { productService } from './product'

export type CartQuote={checkout_terms?:Json;subtotal_paise:number;discount_paise:number;shipping_paise:number;tax_paise:number;total_paise:number;coupon_code:string|null;bundle_id:string|null;delivery_method:string;invalid_items:number;items:Array<{variant_id:string;product_id:string;name:string;sku:string;quantity:number;unit_price_paise:number;available:number;valid:boolean}>}

async function userId() { const { data, error } = await requireSupabase().auth.getUser(); if (error) throw error; if (!data.user) throw new Error('Authentication required.'); return data.user.id }

export const cartService = {
  async getOrCreate(expectedUser?:string) {
    const client=requireSupabase(), id=await userId(); if(expectedUser&&expectedUser!==id)throw new Error('Cart session changed.'); const existing=await client.from('carts').select('*').eq('user_id',id).eq('status','active').maybeSingle();
    if(existing.error) throw existing.error; if(existing.data) return existing.data; const created=await client.from('carts').insert({user_id:id}).select().single(); if(created.error) throw created.error; return created.data
  },
  async items(expectedUser?:string) { const cart=await this.getOrCreate(expectedUser); const {data,error}=await requireSupabase().from('cart_items').select('*').eq('cart_id',cart.id); if(error) throw error; return data },
  async set(variantId:string,quantity:number,expectedUser?:string) { const client=requireSupabase(),cart=await this.getOrCreate(expectedUser); if(quantity<=0){const {error}=await client.from('cart_items').delete().eq('cart_id',cart.id).eq('variant_id',variantId);if(error)throw error;return} const {error}=await client.from('cart_items').upsert({cart_id:cart.id,variant_id:variantId,quantity:Math.min(quantity,99)},{onConflict:'cart_id,variant_id'});if(error)throw error },
  async mergeGuest(items:CartItem[],expectedUser?:string) {
    if (!items.length) return
    const client = requireSupabase()
    const cart = await this.getOrCreate(expectedUser)
    const {data:existing,error} = await client.from('cart_items').select('variant_id,quantity').eq('cart_id',cart.id)
    if (error) throw error
    const guest = new Map<string,number>()
    for (const item of items) {
      if (item.variantId) guest.set(item.variantId,Math.min(99,(guest.get(item.variantId) ?? 0)+item.quantity))
    }
    for (const [id,quantity] of guest) {
      const current = existing.find(entry=>entry.variant_id===id)?.quantity ?? 0
      if (current < quantity) {
        const {error:writeError} = await client.from('cart_items')
          .upsert({cart_id:cart.id,variant_id:id,quantity},{onConflict:'cart_id,variant_id'})
        if (writeError) throw writeError
      }
    }
  },
  async hydrate(expectedUser?:string):Promise<CartItem[]> {
    const items=await this.items(expectedUser)
    if(!items.length)return []
    const {data:variants,error}=await requireSupabase().from('product_variants')
      .select('id,product_id,attributes').in('id',items.map(item=>item.variant_id))
    if(error)throw error
    const products=await productService.getByIds((variants??[]).map(variant=>variant.product_id))
    return items.map(item=>{
      const variant=variants?.find(entry=>entry.id===item.variant_id)
      const product=products.find(entry=>entry.id===variant?.product_id)
      const attributes=variant?.attributes as Record<string,unknown>|null
      const publicVariant=product?.variants.find(entry=>entry.id===item.variant_id)
      return {variantId:item.variant_id,productId:variant?.product_id??'',quantity:item.quantity,
        colour:publicVariant?.colour??String(attributes?.colour??''),size:publicVariant?.size??String(attributes?.size??'')}
    })
  },
  async quote(couponCode?:string,deliveryMethod='standard',bundleId?:string|null,destination?:{city:string;state:string;postal_code:string}){
    const client=requireSupabase()
    const coupon=couponCode?.trim()||null
    const bundle=bundleId??null
    const {data,error}=destination?await client.rpc('core_logistics_quote',{coupon,method:deliveryMethod,bundle,destination}):
      await client.rpc('calculate_cart',{p_coupon_code:coupon,p_delivery_method:deliveryMethod,p_bundle_id:bundle})
    if(error)throw error
    return data as unknown as CartQuote
  },
  async shippingMethods(){const{data,error}=await requireSupabase().from('shipping_methods').select('*').eq('is_active',true).order('logistics_default',{ascending:false}).order('sort_order');if(error)throw error;return data??[]},
}

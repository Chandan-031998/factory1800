import { newRequestId } from '../lib/requestId'
import { requireSupabase } from '../lib/supabase'
import type { Database, Json } from '../types/database.types'

export type AdminRow=Record<string,unknown>&{id:string}
export type AdminResourceTable='collections'|'product_bundles'|'coupons'|'coupon_usage'|'promotions'|'banners'|'homepage_sections'|'navigation_menus'|'content_pages'|'faqs'|'product_reviews'|'newsletter_subscribers'|'contact_messages'|'support_tickets'|'return_requests'|'refunds'|'payments'|'website_settings'|'audit_logs'
export type DashboardData={bookedOrderValue:number;pendingPaymentValue:number;codCollections:number;cancelledOrderValue:number;partiallyCancelledOrderValue?:number;revenue:number;todaySales:number;netSales:number;orders:Record<string,number>;totalOrders:number;customers:number;totalProducts:number;publishedProducts:number;draftProducts:number;lowStock:number;outOfStock:number;pendingReturns:number;returns:number;refunds:number;dailySales:Array<{date:string;value:number}>;monthlyRevenue:Array<{month:string;value:number}>;categorySales:Array<{name:string;value:number}>;bestsellers:Array<{name:string;quantity:number;revenue:number}>;recentOrders:Array<{id:string;order_number:string;status:string;total_paise:number;created_at:string}>;recentCustomers:Array<{id:string;full_name:string;created_at:string}>;inventoryAlerts:Array<{id:string;sku:string;name:string;available:number;reorder_level:number}>}
type OrderStatus=Database['public']['Enums']['order_status']

function fail(error:{message:string}|null){if(error)throw error}

export const adminDataService={
  async permissions(){const {data,error}=await requireSupabase().rpc('get_my_permissions');fail(error);return (data??[]) as string[]},
  async dashboard(from:string,to:string){const {data,error}=await requireSupabase().rpc('admin_dashboard',{p_from:from,p_to:to});fail(error);return data as unknown as DashboardData},
  async notifications(userId:string){const {data,error}=await requireSupabase().from('notifications').select('id,type,title,body,data,read_at,created_at').eq('user_id',userId).or('data->>audience.is.null,data->>audience.neq.vendor').order('created_at',{ascending:false}).limit(20);fail(error);return data??[]},
  async unreadNotifications(userId:string){const {count,error}=await requireSupabase().from('notifications').select('id',{count:'exact',head:true}).eq('user_id',userId).or('data->>audience.is.null,data->>audience.neq.vendor').is('read_at',null);fail(error);return count??0},
  async search(query:string){if(query.trim().length<2)return[];const value=query.trim();const [products,orders,customers]=await Promise.all([requireSupabase().from('products').select('id,name,slug').ilike('name',`%${value}%`).limit(5),requireSupabase().from('orders').select('id,order_number,status').ilike('order_number',`%${value}%`).limit(5),requireSupabase().from('profiles').select('id,full_name').ilike('full_name',`%${value}%`).limit(5)]);fail(products.error);fail(orders.error);fail(customers.error);return[...(products.data??[]).map((item)=>({id:item.id,label:item.name,type:'Product',url:`/admin/products/${item.id}`})),...(orders.data??[]).map((item)=>({id:item.id,label:item.order_number,type:'Order',url:`/admin/orders/${item.id}`})),...(customers.data??[]).map((item)=>({id:item.id,label:item.full_name??'Customer',type:'Customer',url:`/admin/customers?selected=${item.id}`}))]},
  async products(page=1,query='',status='all',filtered?:{ids:string[];count:number}){
    if(filtered&&!filtered.ids.length)return{rows:[] as AdminRow[],count:filtered.count}
    let request=requireSupabase().from('products').select('*',{count:'exact'}).order('updated_at',{ascending:false}).order('id')
    if(filtered)request=request.in('id',filtered.ids)
    else {
      request=request.range((page-1)*20,page*20-1)
      if(query)request=request.or(`name.ilike.%${query}%,external_id.ilike.%${query}%,slug.ilike.%${query}%`)
      if(status!=='all')request=request.eq('status',status as 'draft'|'published'|'archived')
    }
    const {data,error,count}=await request;fail(error)
    const ids=(data??[]).map(item=>item.id)
    if(!ids.length)return{rows:[] as AdminRow[],count:filtered?.count??count??0}
    const [variants,images,categories,inventory]=await Promise.all([
      requireSupabase().from('product_variants').select('id,product_id,sku,selling_price_paise,original_price_paise').in('product_id',ids).order('created_at'),
      requireSupabase().from('product_images').select('product_id,storage_path,is_primary,sort_order').in('product_id',ids).order('sort_order'),
      requireSupabase().from('categories').select('id,name'),
      requireSupabase().from('inventory').select('variant_id,quantity_on_hand,quantity_reserved'),
    ])
    ;[variants,images,categories,inventory].forEach(result=>fail(result.error))
    const rows=(data??[]).map(product=>{const ownVariants=variants.data?.filter(item=>item.product_id===product.id)??[],first=ownVariants[0],variantIds=new Set(ownVariants.map(item=>item.id)),stock=(inventory.data??[]).filter(item=>variantIds.has(item.variant_id)).reduce((sum,item)=>sum+Math.max(item.quantity_on_hand-item.quantity_reserved,0),0),image=(images.data??[]).filter(item=>item.product_id===product.id).sort((a,b)=>Number(b.is_primary)-Number(a.is_primary)||a.sort_order-b.sort_order)[0];return{...product,sku:first?.sku??'—',selling_price_paise:first?.selling_price_paise??0,original_price_paise:first?.original_price_paise??null,available_stock:stock,category_name:categories.data?.find(item=>item.id===product.category_id)?.name??'—',image_path:image?.storage_path??null}})
    return{rows:rows as AdminRow[],count:filtered?.count??count??0}
  },
  async product(id:string){const [product,variants,images,matches]=await Promise.all([requireSupabase().from('products').select('*').eq('id',id).single(),requireSupabase().from('product_variants').select('*').eq('product_id',id).order('created_at'),requireSupabase().from('product_images').select('*').eq('product_id',id).order('sort_order'),requireSupabase().from('matching_products').select('*').eq('product_id',id).order('sort_order')]);fail(product.error);fail(variants.error);fail(images.error);fail(matches.error);if(!product.data)throw new Error('Product not found.');return{product:product.data,variants:variants.data??[],images:images.data??[],matches:matches.data??[]}},
  async saveProduct(values:Database['public']['Tables']['products']['Insert']&{id?:string}){const {id,...payload}=values;const result=id?await requireSupabase().from('products').update(payload).eq('id',id).select().single():await requireSupabase().from('products').insert(payload).select().single();fail(result.error);return result.data},
  async setProducts(ids:string[],status:'draft'|'published'|'archived'){if(status==='archived'){for(const id of ids){const {error}=await requireSupabase().rpc('archive_product',{target_product_id:id});fail(error)}return}const {error}=await requireSupabase().from('products').update({status,published_at:status==='published'?new Date().toISOString():null,archived_at:null}).in('id',ids);fail(error)},
  async bulkPrice(ids:string[],percent:number){const variants=await requireSupabase().from('product_variants').select('id,selling_price_paise,original_price_paise').in('product_id',ids);fail(variants.error);for(const variant of variants.data??[]){const next=Math.max(0,Math.round(variant.selling_price_paise*(1+percent/100)));const{error}=await requireSupabase().from('product_variants').update({selling_price_paise:next,original_price_paise:variant.original_price_paise&&variant.original_price_paise<next?next:variant.original_price_paise}).eq('id',variant.id);fail(error)}},
  async duplicateProduct(id:string){const {product}=await this.product(id);if(!product)throw new Error('Product not found.');const stamp=Date.now().toString().slice(-6);return this.saveProduct({category_id:product.category_id,name:`${product.name} Copy`,slug:`${product.slug}-copy-${stamp}`,description:product.description,care_instructions:product.care_instructions,status:'draft',fabric_id:product.fabric_id,occasion_id:product.occasion_id,primary_colour_id:product.primary_colour_id,metadata:product.metadata,seo_title:product.seo_title,seo_description:product.seo_description,external_id:null})},
  async addVariant(values:Database['public']['Tables']['product_variants']['Insert']){const {data,error}=await requireSupabase().from('product_variants').insert(values).select().single();fail(error);if(data){const inventory=await requireSupabase().from('inventory').insert({variant_id:data.id,quantity_on_hand:0,quantity_reserved:0,reorder_level:0});fail(inventory.error)}return data},
  async uploadProductImages(productId:string,files:File[]){const client=requireSupabase();const existing=await client.from('product_images').select('sort_order').eq('product_id',productId).order('sort_order',{ascending:false}).limit(1);fail(existing.error);let order=(existing.data?.[0]?.sort_order??-1)+1;for(const file of files){const safe=file.name.toLowerCase().replace(/[^a-z0-9.]+/g,'-'),path=`${productId}/${newRequestId()}-${safe}`;const upload=await client.storage.from('product-images').upload(path,file);fail(upload.error);const inserted=await client.from('product_images').insert({product_id:productId,storage_path:path,alt_text:'',sort_order:order++,is_primary:order===1});fail(inserted.error)}},
  async reorderImage(id:string,sort_order:number,is_primary=false,productId?:string){if(is_primary&&productId){const cleared=await requireSupabase().from('product_images').update({is_primary:false}).eq('product_id',productId);fail(cleared.error)}const {error}=await requireSupabase().from('product_images').update({sort_order,is_primary}).eq('id',id);fail(error)},
  async categories(){const {data,error}=await requireSupabase().from('categories').select('*').order('sort_order');fail(error);return data??[]},
  async collections(){const {data,error}=await requireSupabase().from('collections').select('*').order('updated_at',{ascending:false});fail(error);return (data??[]) as AdminRow[]},
  async inventory(){const [inventory,variants,products]=await Promise.all([requireSupabase().from('inventory').select('*').order('updated_at',{ascending:false}),requireSupabase().from('product_variants').select('*'),requireSupabase().from('products').select('id,name')]);fail(inventory.error);fail(variants.error);fail(products.error);return(inventory.data??[]).map((item)=>{const variant=variants.data?.find((entry)=>entry.id===item.variant_id),product=products.data?.find((entry)=>entry.id===variant?.product_id);return{id:item.variant_id,...item,sku:variant?.sku??'',product:product?.name??'Unknown',available:item.quantity_on_hand-item.quantity_reserved}})},
  async adjustInventory(variantId:string,delta:number,reason:string,type:string){const {data,error}=await requireSupabase().rpc('adjust_inventory',{p_variant_id:variantId,p_delta:delta,p_reason:reason,p_type:type});fail(error);return data},
  async inventoryHistory(variantId?:string){let query=requireSupabase().from('inventory_transactions').select('*').order('created_at',{ascending:false}).limit(100);if(variantId)query=query.eq('variant_id',variantId);const{data,error}=await query;fail(error);return(data??[]) as AdminRow[]},
  async orders(){const{data,error}=await requireSupabase().from('orders').select('*').order('created_at',{ascending:false}).limit(200);fail(error);return(data??[]) as AdminRow[]},
  async order(id:string){const [order,items,history,shipments,payments]=await Promise.all([requireSupabase().from('orders').select('*').eq('id',id).single(),requireSupabase().from('order_items').select('*').eq('order_id',id),requireSupabase().from('order_status_history').select('*').eq('order_id',id).order('created_at'),requireSupabase().from('shipments').select('*').eq('order_id',id),requireSupabase().from('payments').select('*').eq('order_id',id)]);fail(order.error);if(!order.data)throw new Error('Order not found.');return{order:order.data,items:items.data??[],history:history.data??[],shipments:shipments.data??[],payments:payments.data??[]}},
  async updateOrderStatus(id:string,status:OrderStatus,note:string){const{data,error}=await requireSupabase().rpc('update_order_status',{p_order_id:id,p_status:status,p_note:note});fail(error);return data},
  async upsertShipment(values:{orderId:string;courier:string;trackingNumber:string;trackingUrl:string;estimated:string;status:Database['public']['Enums']['fulfilment_status']}){const{data,error}=await requireSupabase().rpc('upsert_shipment',{p_order_id:values.orderId,p_courier:values.courier,p_tracking_number:values.trackingNumber,p_tracking_url:values.trackingUrl,p_estimated:values.estimated,p_status:values.status});fail(error);return data},
  async reviewReturn(id:string,status:string,note=''){const{data,error}=await requireSupabase().rpc('review_return',{p_return_id:id,p_status:status,p_note:note});fail(error);return data},
  async customers(){const [profiles,orders]=await Promise.all([requireSupabase().from('profiles').select('*').order('created_at',{ascending:false}),requireSupabase().from('orders').select('user_id,total_paise,status,created_at')]);fail(profiles.error);fail(orders.error);return(profiles.data??[]).map((profile)=>{const own=orders.data?.filter((order)=>order.user_id===profile.id)??[];return{...profile,orders:own.length,total_purchases:own.filter((order)=>order.status!=='cancelled').reduce((sum,order)=>sum+order.total_paise,0)}})},
  async customer(id:string){const [profile,addresses,orders,tickets]=await Promise.all([requireSupabase().from('profiles').select('*').eq('id',id).single(),requireSupabase().from('addresses').select('*').eq('user_id',id),requireSupabase().from('orders').select('*').eq('user_id',id).order('created_at',{ascending:false}),requireSupabase().from('support_tickets').select('*').eq('user_id',id).order('created_at',{ascending:false})]);fail(profile.error);if(!profile.data)throw new Error('Customer not found.');return{profile:profile.data,addresses:addresses.data??[],orders:orders.data??[],tickets:tickets.data??[]}},
  async saveCategory(values:{id?:string;name:string;slug:string;description?:string|null;parent_id?:string|null;image_path?:string|null;sort_order:number;is_active:boolean;vendor_required_documents?:string[];vendor_expiring_documents?:string[]}){const{id,...payload}=values;const result=id?await requireSupabase().from('categories').update(payload).eq('id',id).select().single():await requireSupabase().from('categories').insert(payload).select().single();fail(result.error);return result.data},
  async saveCollection(values:{id?:string;name:string;slug:string;description?:string|null;status:'draft'|'published'|'archived';starts_at?:string|null;ends_at?:string|null}){const{id,...payload}=values;const result=id?await requireSupabase().from('collections').update(payload).eq('id',id).select().single():await requireSupabase().from('collections').insert(payload).select().single();fail(result.error);return result.data},
  async returnRequest(id:string){
    const {data,error}=await requireSupabase().from('return_requests')
      .select('id,order_id,status,reason,details,attachment_paths,request_type,refund_status,reverse_scheduled_at,reverse_tracking_reference,reverse_picked_up_at')
      .eq('id',id).maybeSingle()
    fail(error)
    return data as AdminRow | null
  },
  async resource(table:AdminResourceTable){
    const client=requireSupabase()
    const fields=table==='payments'?'id,order_id,provider,provider_payment_id,amount_paise,status,created_at'
      :table==='product_reviews'?'id,product_id,rating,title,body,status,published_at,created_at':'*'
    const {data,error}=await client.from(table).select(fields).limit(500)
    fail(error)
    return (data??[]) as unknown as AdminRow[]
  },
  async updateResource(table:'collections'|'product_bundles'|'coupons'|'promotions'|'banners'|'homepage_sections'|'navigation_menus'|'content_pages'|'faqs'|'product_reviews'|'support_tickets',id:string,values:Record<string,unknown>){
    const fields=table==='product_reviews'?'id,status':'*'
    const {data,error}=await requireSupabase().from(table).update(values as never).eq('id',id).select(fields).single()
    fail(error)
    return data
  },
  async createResource(table:'product_bundles'|'coupons'|'promotions'|'banners'|'homepage_sections'|'navigation_menus'|'content_pages'|'faqs',values:Record<string,unknown>){const{data,error}=await requireSupabase().from(table).insert(values as never).select().single();fail(error);return data},
  async deleteBanner(id:string){
    const {error}=await requireSupabase().from('banners').delete().eq('id',id).select('id').single()
    fail(error)
  },
  async settings(){const{data,error}=await requireSupabase().from('website_settings').select('*').order('key');fail(error);return data??[]},
  async saveSetting(key:string,value:Json,is_public=false,description?:string){const{data,error}=await requireSupabase().from('website_settings').upsert({key,value,is_public,description:description??null}).select().single();fail(error);return data},
}

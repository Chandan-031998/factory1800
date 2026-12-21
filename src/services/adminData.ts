import { adminPageSize, allPages, type ResultPage } from '../lib/adminTable'
import { requireSupabase } from '../lib/supabase'
import type { Database, Json } from '../types/database.types'

export type AdminRow=Record<string,unknown>&{id:string}
export type AdminResourceTable='collections'|'product_bundles'|'coupons'|'coupon_usage'|'promotions'|'banners'|'homepage_sections'|'navigation_menus'|'content_pages'|'faqs'|'product_reviews'|'newsletter_subscribers'|'contact_messages'|'support_tickets'|'return_requests'|'refunds'|'payments'|'website_settings'|'audit_logs'
export type DashboardData={bookedOrderValue:number;pendingPaymentValue:number;codCollections:number;cancelledOrderValue:number;partiallyCancelledOrderValue?:number;cashfreeCollections?:number;cashfreePendingRefunds?:number;cashfreePaymentExceptions?:number;cashfreeSettlements?:number|null;cashfreeSettlementGatewayFees?:number|null;cashfreeSettlementGatewayTaxes?:number|null;cashfreeSettlementFees?:number|null;cashfreeSettlementTaxes?:number|null;cashfreeSettlementAdjustments?:number|null;revenue:number;todaySales:number;netSales:number;orders:Record<string,number>;totalOrders:number;customers:number;totalProducts:number;publishedProducts:number;draftProducts:number;lowStock:number;outOfStock:number;pendingReturns:number;returns:number;refunds:number;dailySales:Array<{date:string;value:number}>;monthlyRevenue:Array<{month:string;value:number}>;categorySales:Array<{name:string;value:number}>;bestsellers:Array<{name:string;quantity:number;revenue:number}>;recentOrders:Array<{id:string;order_number:string;status:string;total_paise:number;created_at:string}>;recentCustomers:Array<{id:string;full_name:string;created_at:string}>;inventoryAlerts:Array<{id:string;sku:string;name:string;available:number;reorder_level:number}>}
type OrderStatus=Database['public']['Enums']['order_status']


type Tables=Database['public']['Tables']
export type CustomerListRow=Pick<Tables['profiles']['Row'],'id'|'full_name'|'phone'|'created_at'|'marketing_consent'>&{
  orders:number;total_purchases:number
}
type CustomerDetail={
  profile:Tables['profiles']['Row'];addresses:Tables['addresses']['Row'][];account_status:string
  orders:Array<Pick<Tables['orders']['Row'],'id'|'order_number'|'status'|'payment_method'|'payment_status'|'total_paise'|'created_at'>>
  tickets:AdminRow[];returns:AdminRow[]
}

const resourceFields:Record<AdminResourceTable,string>={
  collections:'id,name,slug,description,status,starts_at,ends_at,created_at',
  product_bundles:'id,name,slug,description,status,fixed_price_paise,starts_at,ends_at,created_at',
  coupons:'id,code,description,discount_type,discount_value,minimum_order_paise,maximum_discount_paise,starts_at,ends_at,total_usage_limit,per_user_limit,is_active,created_at',
  coupon_usage:'id,coupon_id,order_id,discount_paise,created_at',
  promotions:'id,name,slug,starts_at,ends_at,is_active,created_at',
  banners:'id,name,heading,body,image_path,mobile_image_path,link_label,link_url,placement,is_published,sort_order,starts_at,ends_at,created_at',
  homepage_sections:'id,section_key,section_type,heading,content,sort_order,is_published,created_at',
  navigation_menus:'id,menu_key,label,url,parent_id,sort_order,is_published,created_at',
  content_pages:'id,slug,title,excerpt,body,is_published,published_at,created_at',
  faqs:'id,question,answer,category,sort_order,is_published,created_at',
  product_reviews:'id,product_id,rating,title,body,status,published_at,created_at',
  newsletter_subscribers:'id,email,status,consent_source,created_at',
  contact_messages:'id,name,email,subject,status,created_at',
  support_tickets:'id,subject,status,priority,created_at',
  return_requests:'id,order_id,reason,status,request_type,refund_status,created_at',
  refunds:'id,order_id,amount_paise,status,reason,created_at',
  payments:'id,order_id,provider,provider_payment_id,amount_paise,status,created_at',
  website_settings:'key,value,is_public,description',
  audit_logs:'id,action,table_name,actor_id,record_id,created_at',
}
export const resourceSearch:Partial<Record<AdminResourceTable,string[]>>={
  collections:['name','slug'],product_bundles:['name','slug'],coupons:['code','description'],promotions:['name','slug'],
  banners:['name','heading'],homepage_sections:['section_key','heading'],navigation_menus:['label','url'],
  content_pages:['title','slug'],faqs:['question','category'],product_reviews:['title','body'],newsletter_subscribers:['email'],
  contact_messages:['name','email','subject'],support_tickets:['subject'],return_requests:['reason','status'],
  refunds:['reason'],payments:['provider','provider_payment_id'],audit_logs:['action','table_name','record_id'],
}
function searchFilter(fields:string[],term:string){
  const value=term.replaceAll('\\','\\\\').replaceAll('"','\\"')
  return fields.map(field=>`${field}.ilike."%${value}%"`).join(',')
}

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
      if(query)request=request.or(searchFilter(['name','external_id','slug'],query))
      if(status!=='all')request=request.eq('status',status as 'draft'|'published'|'archived')
    }
    const {data,error,count}=await request;fail(error)
    const ids=(data??[]).map(item=>item.id)
    if(!ids.length)return{rows:[] as AdminRow[],count:filtered?.count??count??0}
    const [variants,images,categories]=await Promise.all([
      requireSupabase().from('product_variants').select('id,product_id,sku,selling_price_paise,original_price_paise').in('product_id',ids).order('created_at'),
      requireSupabase().from('product_images').select('product_id,storage_path,is_primary,sort_order').in('product_id',ids).order('sort_order'),
      requireSupabase().from('categories').select('id,name'),
    ])
    ;[variants,images,categories].forEach(result=>fail(result.error))
    const variantIds=variants.data?.map(variant=>variant.id)??[]
    const inventory=variantIds.length
      ?await requireSupabase().from('inventory').select('variant_id,quantity_on_hand,quantity_reserved').in('variant_id',variantIds)
      :{data:[],error:null}
    fail(inventory.error)
    const rows=(data??[]).map(product=>{const ownVariants=variants.data?.filter(item=>item.product_id===product.id)??[],first=ownVariants[0],variantIds=new Set(ownVariants.map(item=>item.id)),stock=(inventory.data??[]).filter(item=>variantIds.has(item.variant_id)).reduce((sum,item)=>sum+Math.max(item.quantity_on_hand-item.quantity_reserved,0),0),image=(images.data??[]).filter(item=>item.product_id===product.id).sort((a,b)=>Number(b.is_primary)-Number(a.is_primary)||a.sort_order-b.sort_order)[0];return{...product,sku:first?.sku??'—',selling_price_paise:first?.selling_price_paise??0,original_price_paise:first?.original_price_paise??null,available_stock:stock,category_name:categories.data?.find(item=>item.id===product.category_id)?.name??'—',image_path:image?.storage_path??null}})
    return{rows:rows as AdminRow[],count:filtered?.count??count??0}
  },
  async product(id:string){const [product,variants,images,matches]=await Promise.all([requireSupabase().from('products').select('*').eq('id',id).single(),requireSupabase().from('product_variants').select('*').eq('product_id',id).order('created_at'),requireSupabase().from('product_images').select('*').eq('product_id',id).order('sort_order'),requireSupabase().from('matching_products').select('*').eq('product_id',id).order('sort_order')]);fail(product.error);fail(variants.error);fail(images.error);fail(matches.error);if(!product.data)throw new Error('Product not found.');return{product:product.data,variants:variants.data??[],images:images.data??[],matches:matches.data??[]}},
  async setProducts(ids:string[],status:'draft'|'published'|'archived'){
    const {error}=await requireSupabase().rpc('set_catalogue_product_status',{targets:ids,next_status:status})
    fail(error)
  },
  async duplicateProduct(id:string){
    const {data,error}=await requireSupabase().rpc('duplicate_catalogue_product',{source:id})
    fail(error)
    return data
  },
  async categories(){const {data,error}=await requireSupabase().from('categories').select('*').order('sort_order');fail(error);return data??[]},
  async collections(){const {data,error}=await requireSupabase().from('collections').select('*').order('updated_at',{ascending:false});fail(error);return (data??[]) as AdminRow[]},
  async inventoryPage(page:number,search='',filter='all'){
    const {data,error}=await requireSupabase().rpc('admin_storefront_inventory',{p_page:page,p_search:search,p_filter:filter})
    fail(error)
    return data as unknown as ResultPage<{id:string;sku:string;product:string;quantity_on_hand:number;
      quantity_reserved:number;reorder_level:number;available:number;updated_at:string}>
  },
  async inventory(filter='all'){return allPages(page=>this.inventoryPage(page,'',filter))},
  async adjustInventory(variantId:string,delta:number,reason:string,type:string){const {data,error}=await requireSupabase().rpc('adjust_inventory',{p_variant_id:variantId,p_delta:delta,p_reason:reason,p_type:type});fail(error);return data},
  async inventoryHistory(variantId:string,page=1){
    const {data,error,count}=await requireSupabase().from('inventory_transactions').select('*',{count:'exact'})
      .eq('variant_id',variantId).order('created_at',{ascending:false}).order('id')
      .range((page-1)*adminPageSize,page*adminPageSize-1)
    fail(error)
    return {rows:(data??[]) as AdminRow[],count:count??0}
  },
  async ordersPage(page:number,search='',stage='all'){
    const {data,error}=await requireSupabase().rpc('admin_storefront_orders',{p_page:page,p_search:search,p_stage:stage})
    fail(error)
    return data as unknown as ResultPage<AdminRow>
  },
  async orders(){return allPages(page=>this.ordersPage(page))},
  async order(id:string){const [order,items,history,shipments,payments]=await Promise.all([requireSupabase().from('orders').select('*').eq('id',id).single(),requireSupabase().from('order_items').select('*').eq('order_id',id),requireSupabase().from('order_status_history').select('*').eq('order_id',id).order('created_at'),requireSupabase().from('shipments').select('*').eq('order_id',id),requireSupabase().from('payments').select('*').eq('order_id',id)]);fail(order.error);if(!order.data)throw new Error('Order not found.');return{order:order.data,items:items.data??[],history:history.data??[],shipments:shipments.data??[],payments:payments.data??[]}},
  async updateOrderStatus(id:string,status:OrderStatus,note:string){const{data,error}=await requireSupabase().rpc('update_order_status',{p_order_id:id,p_status:status,p_note:note});fail(error);return data},
  async upsertShipment(values:{orderId:string;courier:string;trackingNumber:string;trackingUrl:string;estimated:string;status:Database['public']['Enums']['fulfilment_status']}){const{data,error}=await requireSupabase().rpc('upsert_shipment',{p_order_id:values.orderId,p_courier:values.courier,p_tracking_number:values.trackingNumber,p_tracking_url:values.trackingUrl,p_estimated:values.estimated,p_status:values.status});fail(error);return data},
  async reviewReturn(id:string,status:string,note=''){const{data,error}=await requireSupabase().rpc('review_return',{p_return_id:id,p_status:status,p_note:note});fail(error);return data},
  async customersPage(page:number,search=''){
    const {data,error}=await requireSupabase().rpc('admin_storefront_customers',{p_page:page,p_search:search})
    fail(error)
    return data as unknown as ResultPage<CustomerListRow>
  },
  async customers(){return allPages(page=>this.customersPage(page))},
  async customer(target:string){
    const {data,error}=await requireSupabase().rpc('admin_storefront_customer',{target})
    fail(error)
    return data as unknown as CustomerDetail
  },
  async saveCategory(values:{id?:string;name:string;slug:string;description?:string|null;parent_id?:string|null;image_path?:string|null;sort_order:number;is_active:boolean;vendor_required_documents?:string[];vendor_expiring_documents?:string[]}){const{id,...payload}=values;const result=id?await requireSupabase().from('categories').update(payload).eq('id',id).select().single():await requireSupabase().from('categories').insert(payload).select().single();fail(result.error);return result.data},
  async saveCollection(values:{id?:string;name:string;slug:string;description?:string|null;status:'draft'|'published'|'archived';starts_at?:string|null;ends_at?:string|null}){const{id,...payload}=values;const result=id?await requireSupabase().from('collections').update(payload).eq('id',id).select().single():await requireSupabase().from('collections').insert(payload).select().single();fail(result.error);return result.data},
  async returnRequest(id:string){
    const {data,error}=await requireSupabase().from('return_requests')
      .select('id,order_id,status,reason,details,attachment_paths,request_type,refund_status,reverse_scheduled_at,reverse_tracking_reference,reverse_picked_up_at')
      .eq('id',id).maybeSingle()
    fail(error)
    return data as AdminRow | null
  },
  async resourcePage(table:AdminResourceTable,page:number,search=''):Promise<ResultPage<AdminRow>>{
    const fields=resourceFields[table]
    const primary=table==='website_settings'?'key':'id'
    let request=requireSupabase().from(table).select(fields,{count:'exact'})
    if(table!=='website_settings')request=request.order('created_at',{ascending:false})
    const term=search.trim().slice(0,160)
    if(term&&resourceSearch[table]?.length)request=request.or(searchFilter(resourceSearch[table]!,term))
    const {data,error,count}=await request.order(primary).range((page-1)*adminPageSize,page*adminPageSize-1)
    fail(error)
    const rows=(data??[]) as unknown as AdminRow[]
    return {rows:table==='website_settings'?rows.map(row=>({...row,id:String(row.key)})):rows,count:count??0}
  },
  async resource(table:AdminResourceTable){return allPages(page=>this.resourcePage(table,page))},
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

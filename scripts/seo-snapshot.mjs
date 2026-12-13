import { loadEnv } from 'vite'
import { readFile } from 'node:fs/promises'
import { config, safeImage } from '../src/features/seo/metadata.mjs'

const pageSize = 60

export async function loadSnapshot() {
  if (process.env.SEO_FIXTURE) return JSON.parse(await readFile(process.env.SEO_FIXTURE,'utf8'))
  const env = { ...loadEnv('production',process.cwd(),'VITE_'), ...process.env }
  const url = env.VITE_SUPABASE_URL
  const key = env.VITE_SUPABASE_PUBLISHABLE_KEY
  if (process.env.SEO_OFFLINE === '1' || (!url && !key)) return { source:'offline', products:[], categories:[], content:[], faqs:[], banners:[], business:{}, settings:{} }
  if (!url || !key) throw new Error('Provide the Supabase URL and browser publishable key to generate the catalogue.')
  const origin = new URL(url)
  const browserKey = key.startsWith('sb_publishable_') ||
    (() => { try { return JSON.parse(Buffer.from(key.split('.')[1],'base64url').toString()).role === 'anon' } catch { return false } })()
  if (!browserKey || !(origin.protocol === 'https:' || ['127.0.0.1','localhost'].includes(origin.hostname))) {
    throw new Error('SEO snapshots require a browser-safe Supabase key and an HTTPS or loopback origin.')
  }
  const headers = { apikey:key, ...(key.startsWith('sb_publishable_') ? {} : { Authorization:'Bearer '+key }) }
  async function read(resource, params = {}, body, missingOkay = false) {
    const endpoint = new URL('/rest/v1/'+resource,origin)
    for (const [key,value] of Object.entries(params)) endpoint.searchParams.set(key,value)
    const response = await fetch(endpoint,{ headers:{ ...headers, ...(body ? { 'Content-Type':'application/json' } : {}) },
      ...(body ? { method:'POST',body:JSON.stringify(body) } : {}),signal:AbortSignal.timeout(15000) })
    if (missingOkay && response.status === 404) return {}
    if (!response.ok) throw new Error('Public Supabase read failed for '+resource+' ('+response.status+')')
    return response.json()
  }
  async function paginate(resource, params = {}) {
    const result = []
    for (let offset=0;;offset+=pageSize) {
      const rows = await read(resource,{...params,limit:pageSize,offset})
      result.push(...rows)
      if (rows.length < pageSize) return result
    }
  }
  const now = new Date().toISOString()
  const [raw,categories,content,faqs,banners,settingsRows,navigation,fabrics,occasions,colours] = await Promise.all([
    paginate('products',{select:'id,slug,category_id,seo_title,seo_description,updated_at,published_at,status',
      status:'eq.published',published_at:'lte.'+now,order:'id.asc'}),
    paginate('categories',{select:'id,name,slug,description,updated_at,parent_id,is_active',is_active:'eq.true',order:'id.asc'}),
    paginate('content_pages',{select:'slug,title,excerpt,body,seo_title,seo_description,updated_at,published_at',
      is_published:'eq.true',published_at:'lte.'+now,order:'slug.asc'}),
    paginate('faqs',{select:'question,answer',is_published:'eq.true',order:'sort_order.asc,id.asc'}),
    paginate('banners',{select:'id,name,image_path,mobile_image_path,heading,body,link_label,link_url,placement,sort_order,updated_at',is_published:'eq.true',order:'sort_order.asc,id.asc'}),
    read('website_settings',{select:'key,value',key:'in.(business_identity,storefront_seo)',is_public:'eq.true'}),
    paginate('navigation_menus',{select:'label,url,parent_id',is_published:'eq.true',order:'sort_order.asc,id.asc'}),
    ...['fabrics','occasions','colours'].map(table=>paginate(table,{select:'name',is_active:'eq.true',order:'name.asc,id.asc'})),
  ])
  const list = []
  for (let page=1;;page++) {
    const result = await read('rpc/search_catalog',{}, { p_page:page,p_page_size:pageSize })
    list.push(...result.items)
    if (list.length >= result.total || !result.items.length) break
  }
  const source = new Map(raw.map(row => [row.id,row]))
  const modified = {}
  const disclosures = {}
  for (let offset=0;offset<list.length;offset+=pageSize) {
    const productIds=list.slice(offset,offset+pageSize).map(item=>item.id)
    const [dates,labels] = await Promise.all([
      read('rpc/catalog_seo_modified',{}, { product_ids:productIds },true),
      read('rpc/catalog_listing_disclosures',{}, { product_ids:productIds },true),
    ])
    Object.assign(modified,dates)
    Object.assign(disclosures,labels)
  }
  const products = list.flatMap(item => {
    const row = source.get(item.id)
    if (!row) return []
    const images = (item.images ?? []).filter(image => image.path).map(image => {
      const path = image.path
      const url = path.startsWith('demo/') ? '/images/'+path.slice(5) : path.startsWith('/') ? path :
        new URL('/storage/v1/object/public/product-images/'+path.split('/').map(encodeURIComponent).join('/'),origin).href
      return safeImage(url,config.logo)
    }).filter(url => url !== config.origin+config.logo)
    return [{ ...item, categoryId:row.category_id, publishedAt:row.published_at, disclosure:disclosures[item.id], updatedAt:modified[item.id] ?? row.updated_at, seoTitle:row.seo_title, seoDescription:row.seo_description,
      price:item.price/100, available:item.variants.some(variant => variant.available), images,
      variants:item.variants.map(variant => ({ ...variant,price:variant.price/100 })),
      imageAlts:(item.images ?? []).map(image => image.alt ?? '') }]
  })
  const setting = key => settingsRows.find(row => row.key===key)?.value ?? {}
  return { source:'public Supabase', products, categories, content, faqs, banners, storageOrigin:origin.origin, business:setting('business_identity'), settings:setting('storefront_seo'), navigation, filters:{
    fabrics:fabrics.map(item=>item.name),occasions:occasions.map(item=>item.name),colours:colours.map(item=>item.name),
  } }
}

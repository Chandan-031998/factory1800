import { writeFile } from 'node:fs/promises'
import { resolve } from 'node:path'

const siteUrl=(process.env.SITE_URL||process.env.VITE_SITE_URL||'').replace(/\/$/,'')
const supabaseUrl=process.env.VITE_SUPABASE_URL
const publicKey=process.env.VITE_SUPABASE_PUBLISHABLE_KEY
if(!siteUrl||!supabaseUrl||!publicKey)throw new Error('SITE_URL, VITE_SUPABASE_URL and VITE_SUPABASE_PUBLISHABLE_KEY are required')
if(!/^https:\/\//.test(siteUrl))throw new Error('SITE_URL must be an HTTPS production origin')

const response=await fetch(`${supabaseUrl}/rest/v1/products?select=slug,updated_at&status=eq.published&published_at=lte.${encodeURIComponent(new Date().toISOString())}`,{headers:{apikey:publicKey,Authorization:`Bearer ${publicKey}`}})
if(!response.ok)throw new Error(`Unable to load published products (${response.status})`)
const products=await response.json()
const staticPaths=['/','/products','/sarees','/blouses','/jewellery','/accessories','/saree-essentials','/new-arrivals','/bestsellers','/complete-the-look','/about','/contact','/faqs','/shipping','/returns','/privacy','/terms','/saree-care','/size-guide','/cancellation']
const entries=[...staticPaths.map((path)=>({path})),...products.map((product)=>({path:`/products/${product.slug}`,modified:product.updated_at}))]
const escape=(value)=>value.replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;').replaceAll("'",'&apos;')
const xml=`<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${entries.map((entry)=>`  <url><loc>${escape(`${siteUrl}${entry.path}`)}</loc>${entry.modified?`<lastmod>${new Date(entry.modified).toISOString()}</lastmod>`:''}</url>`).join('\n')}\n</urlset>\n`
await writeFile(resolve('dist/sitemap.xml'),xml,'utf8')
console.log(`Generated sitemap with ${entries.length} URLs.`)

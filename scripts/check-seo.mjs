import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { resolve,join } from 'node:path'
import { JSDOM } from 'jsdom'
import { config } from '../src/features/seo/metadata.mjs'

const dist = resolve(process.env.SEO_OUT_DIR || 'dist')
const report = JSON.parse(await readFile(process.env.SEO_REPORT_PATH || 'seo-audit.json','utf8'))
const origin = process.env.SEO_TEST_ORIGIN
const load = async (path, file) => {
  if (origin) {
    const response=await fetch(new URL(path,origin),{redirect:'manual',signal:AbortSignal.timeout(8000)})
    return {body:await response.text(),status:response.status,headers:response.headers}
  }
  return {body:await readFile(join(dist,file),'utf8'),status:200}
}
const expected = new Map(report.routes.map(route=>[route.path,route]))
const issues = []
const counts = {canonical:0,structuredData:0,headings:0,missingImages:0,brokenLinks:0}
const inventory = new Map()
for (const route of expected.values()) {
  const error = route.type==='error'
  const path = error ? '/seo-check-missing-page' : route.path
  const file = error ? '__errors/404.html' : route.path==='/' ? 'index.html' : '__pages'+route.path+'.html'
  const {body,status}=await load(path,file)
  assert.equal(status,origin&&error?404:200,path)
  const { window } = new JSDOM(body,{url:config.origin+path})
  const { document }=window
  const note=(message,key) => {issues.push(path+' '+message);counts[key]++}
  const canonical=document.querySelectorAll('link[rel="canonical"]')
  if (canonical.length!==1 || canonical[0].href!==route.canonical) note('has an invalid canonical','canonical')
  if (!error && route.type!=='private' && document.querySelectorAll('h1').length!==1) note('does not have exactly one initial heading','headings')
  assert.equal(document.querySelectorAll('title').length,1,path)
  assert.equal(document.querySelectorAll('meta[name="description"]').length,1,path)
  assert.equal(document.title,route.title,path)
  assert.equal(document.querySelector('meta[name="robots"]').content.startsWith('noindex'),route.noindex,path)
  const schema=document.querySelector('script[data-fact18-schema]')
  if (!route.noindex) {
    try {
      const graph=JSON.parse(schema.textContent)['@graph']
      const ids=new Set(graph.map(item=>item['@id']))
      assert.equal(graph.length,ids.size)
      assert(graph.some(item=>item['@type']==='WebPage'||item['@type']==='CollectionPage'))
      if (route.type==='products') {
        const product=graph.find(item=>item['@type']==='Product')
        assert(product?.name && product.url===route.canonical)
        if(product.offers)assert(product.offers.price>=0 && product.offers.priceCurrency==='INR')
      }
      if (route.path==='/') assert(graph.some(item=>item['@type']==='WebSite'&&item.url===config.origin+'/'))
      for (const item of graph) assert(!JSON.stringify(item).match(/https?:\/\/(www\.)?factory1800\.com(?:[/"']|$)/i))
    } catch (error) { note('has invalid structured data: '+error.message,'structuredData') }
  }
  for (const anchor of document.querySelectorAll('a[href]')) {
    const url=new URL(anchor.href)
    if (url.origin!==config.origin) continue
    if (!expected.has(url.pathname) && !Object.hasOwn(report.redirects,url.pathname))
      note('links to unknown '+url.pathname,'brokenLinks')
  }
  for (const image of document.querySelectorAll('img[src]')) {
    const url=new URL(image.src)
    if (url.origin===config.origin) inventory.set(url.pathname,path)
  }
  for (const source of document.querySelectorAll('source[srcset]')) {
    for (const candidate of source.srcset.split(',')) {
      const asset=new URL(candidate.trim().split(/\s+/)[0],config.origin)
      if (asset.origin===config.origin) inventory.set(asset.pathname,path)
    }
  }
  window.close()
}
for (const [asset,path] of inventory) {
  try {
    if (origin) {
      const response=await fetch(new URL(asset,origin),{method:'HEAD'})
      assert(response.ok && response.headers.get('content-type')?.startsWith('image/'))
    } else await readFile(join(dist,asset))
  } catch { issues.push(path+' references missing '+asset);counts.missingImages++ }
}
const parseXml = value => {
  const parsed=new JSDOM(value,{contentType:'application/xml'})
  const result=[...parsed.window.document.getElementsByTagName('loc')].map(node=>node.textContent)
  parsed.window.close()
  return result
}
const sitemap=(await load('/sitemap.xml','sitemap.xml')).body
const mapPaths=parseXml(sitemap)
const pageUrls=[]
for (const address of mapPaths) {
  const path=new URL(address).pathname
  const locations=parseXml((await load(path,path.slice(1))).body)
  if (!path.startsWith('/sitemap-images')) pageUrls.push(...locations)
}
assert.equal(new Set(pageUrls).size,pageUrls.length,'duplicate sitemap URLs')
assert.deepEqual(pageUrls.sort(),report.routes.filter(route=>!route.noindex).map(route=>route.canonical).sort(),'sitemap coverage')
const robots=(await load('/robots.txt','robots.txt')).body
assert(robots.includes('Sitemap: '+config.origin+'/sitemap.xml')&&!robots.includes('Disallow:'))
const icons=['favicon.ico','favicon-32x32.png','favicon-48x48.png','favicon-96x96.png','apple-touch-icon.png',
  'android-chrome-192x192.png','android-chrome-512x512.png','site.webmanifest']
for (const name of icons) {
  if (!origin) {await readFile(join(dist,name));continue}
  const response=await fetch(new URL('/'+name,origin),{method:'HEAD'})
  assert(response.ok && /^(image\/|application\/manifest\+json)/.test(response.headers.get('content-type')??''),name)
}
if (origin) {
  for (const [from,to] of Object.entries({...report.redirects,'/index.html':'/','/sarees/':'/sarees','/sarees/index.html':'/sarees'})) {
    const response=await fetch(new URL(from,origin),{redirect:'manual'})
    assert.equal(response.status,301,from)
    assert.equal(new URL(response.headers.get('location'),origin).pathname,to,from)
  }
  const filter=await fetch(new URL('/sarees?sort=low',origin))
  assert.match(filter.headers.get('x-robots-tag')??'',/noindex/)
  assert.equal((await fetch(new URL('/images/seo-invalid.png',origin))).status,404)
  assert.equal((await fetch(new URL('/products/seo-invalid',origin))).status,404)
}
console.log(JSON.stringify({mode:origin?'Apache HTTP':'local files',checkedRoutes:expected.size,indexable:pageUrls.length,
  assets:inventory.size+icons.length, ...counts,issues},null,2))
assert.equal(issues.length,0,'SEO checks found errors')

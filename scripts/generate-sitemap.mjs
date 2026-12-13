import { mkdir, readFile, readdir, rm, writeFile } from 'node:fs/promises'
import { dirname, join, resolve } from 'node:path'
import { config, categoryPath, headFields, makeMetadata, makeSchema, productDescription, safeImage, socialProfiles, textSummary } from '../src/features/seo/metadata.mjs'
import { defaultSupportMobile, telephoneHref, whatsAppHref } from '../src/features/business/support-contact.ts'
import { informationRoutes, policies } from '../src/features/business/policies.ts'
import { storefrontProduct, storefrontSeed } from './storefront-seed.mjs'
import { loadSnapshot } from './seo-snapshot.mjs'

const dist = resolve(process.env.SEO_OUT_DIR || 'dist')
const href = /^[a-z0-9-]+(?:\/[a-z0-9-]+)*$/
const unicode = value => String(value ?? '')
const text = value => unicode(value).replace(/[&<>"']/g,char => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[char]))
const json = value => JSON.stringify(value).replace(/</g,'\\u003c')
const url = path => config.origin+path
const fileOf = path => path === '/' ? 'index.html' : '__pages'+path+'.html'
const link = (path,name) => `<a href="${text(path)}">${text(name)}</a>`
const date = value => value && Number.isFinite(Date.parse(value)) ? new Date(value).toISOString() : undefined
const snapshot = await loadSnapshot()
if (process.env.SEO_SNAPSHOT_PATH) await writeFile(process.env.SEO_SNAPSHOT_PATH,JSON.stringify(snapshot))
const shell = await readFile(join(dist,'index.html'),'utf8')
const template = shell.replace(/<!-- SEO:HEAD -->[\s\S]*?<!-- \/SEO:HEAD -->/,'<!-- SEO:HEAD --><!-- /SEO:HEAD -->')
  .replace(/<!-- SEO:BODY -->[\s\S]*?<!-- \/SEO:BODY -->/,'<!-- SEO:BODY --><!-- /SEO:BODY -->')
const hosting = await readFile('hosting/production.htaccess','utf8')
const snapshotRoutes = new Map()
const { products, categories, content, faqs, business, settings, banners=[] } = snapshot
const contentBySlug = new Map(content.map(item => [item.slug,item]))

function add(path, details, body, { category=false, product, items, modified, type='pages', breadcrumbs, index=true }={}) {
  if (path !== '/' && !href.test(path.slice(1))) throw new Error('Unsafe published URL: '+path)
  if (snapshotRoutes.has(path)) throw new Error('Duplicate route: '+path)
  const meta = makeMetadata(path,{ ...details,noindex:!index },{ support_mobile:defaultSupportMobile,...business },settings)
  const crumbs = breadcrumbs ?? (path === '/' ? [] : [{ name:'Home',path:'/' },{ name:meta.heading,path }])
  const schema = makeSchema(meta,{category,product,items,breadcrumbs:crumbs})
  snapshotRoutes.set(path,{meta,schema,body,crumbs,modified:date(modified),type,product,images:product?.images ?? []})
}

const byCategory = new Map()
for (const product of products) {
  const key = product.categoryId ?? product.category
  const items = byCategory.get(key) ?? []
  items.push(product)
  byCategory.set(key,items)
}
const categoryStock = (path) => {
  if (path === '/new-arrivals') return products.filter(product => product.isNew)
  if (path === '/bestsellers') return products.filter(product => product.isBestseller)
  const category = categories.find(item => categoryPath(item.slug) === path)
  return category ? byCategory.get(category.id) ?? [] :
    ['/sarees','/blouses','/jewellery','/accessories','/saree-essentials'].includes(path)
      ? products.filter(product => categoryPath(product.category) === path) : products
}
const cardGrid = (items) => items.length ? `<ul class="product-grid seo-product-cards">${items.map((item,index)=>{
  const card = storefrontProduct(item)
  const stem = /^\/images\/(product-[1-8])\.jpg$/.exec(card.image)?.[1]
  const sources = stem ? ['avif','webp'].map(format=>
    `<source type="image/${format}" srcset="/images/optimized/${stem}-640.${format} 640w, /images/optimized/${stem}-1280.${format} 1280w" sizes="(max-width: 760px) 48vw, 25vw">`).join('') : ''
  return `<li class="product-card"><a href="/products/${text(card.slug)}" aria-label="${text(card.name)}">
    <picture>${sources}<img src="${text(card.image)}" alt="${text(item.imageAlts?.[0] || card.name)}" width="640" height="800"${index<4?'':' loading="lazy"'}></picture>
    <span>${text(card.name)}</span></a>${card.sponsored?'<p><strong>Sponsored</strong></p>':''}
    <strong>${text(new Intl.NumberFormat('en-IN',{style:'currency',currency:'INR',maximumFractionDigits:0}).format(card.price))}</strong></li>`
}).join('')}</ul>` : ''

const productLinks = (items) => items.length ? `<ul class="seo-product-list">${items.map(item =>
  `<li>${link('/products/'+item.slug,item.name)}</li>`).join('')}</ul>` : ''
const sections = (items) => items.map(([title,copy]) =>
  `<section><h2>${text(title)}</h2><p>${text(textSummary(copy))}</p></section>`).join('')
const readBody = item => item?.body?.sections?.length
  ? item.body.sections.filter(section => section && section.title && section.copy).map(section => [section.title,section.copy])
  : item?.body?.text ? [[item.title,item.body.text]] : []
const supportMobile = business.support_mobile ?? defaultSupportMobile
const supportLink = supportMobile ? link(telephoneHref(supportMobile),supportMobile) : ''
const footerProfiles = socialProfiles(business)
const whatsApp = whatsAppHref(supportMobile)
if (whatsApp) footerProfiles.push(['WhatsApp', whatsApp])
const footerSocials = footerProfiles.map(([name, profile]) =>
  `<a href="${text(profile)}" target="_blank" rel="noopener noreferrer"><span class="footer-social-icon footer-social-icon--${name.toLowerCase()}" aria-hidden="true"></span>${text(name)}</a>`)
const companyBlock = () => `<section><h2>${text(config.legalName)}</h2><p>(One Person Company)</p>${
  [['Registered Office',business.registered_office],['CIN',business.cin],['GSTIN',business.gstin],['Email',business.business_email],
    ['Telephone',business.telephone],['Grievance Contact',business.grievance_name]].filter(([,value])=>value)
    .map(([label,value])=>`<p><strong>${text(label)}</strong> ${text(value)}</p>`).join('')
}</section>`

for (const [path,[heading,title,description]] of Object.entries(config.pages)) {
  let body = `<p>${text(description)}</p>`
  const details = { heading,title,description }
  let modified
  let index = true
  if (path === '/') {
    body = `<section class="shell seo-main"><h2>Explore the Factory1800 collection</h2>${productLinks(products.slice(0,12))}
      ${companyBlock()}</section>`
    modified = banners.map(banner=>banner.updated_at).filter(Boolean).sort().at(-1)
  } else if (path === '/custom-studio') {
    body += `<h2>Start a personalised request</h2><p>Choose an existing piece or share an original design idea, along with your preferences and reference images.</p><p>${link('/custom-studio/customise','Customise a piece')} · ${link('/custom-studio/create-design','Create a design')}</p>`
  } else if (path === '/about-us') {
    body += sections([['Our Story',`${config.brand} is a fashion and lifestyle venture of ${config.legalName}, bringing together the richness of Indian heritage and contemporary fashion. From timeless sarees and beautifully crafted blouses to jewellery and distinctive accessories, our collections celebrate individuality, craftsmanship and elegance.`],
      ['Our Parent Company','Factory1800 is a venture of Arha Groups, reflecting a shared appreciation for Indian heritage, thoughtful design and craftsmanship.']])
    body += `<p>${link(config.parentUrl,'Discover Arha Groups')} · ${link('/custom-studio','Explore Custom Studio')}</p>`
  } else if (path === '/faqs') {
    body += sections(faqs.map(item => [item.question,item.answer]))
    index = faqs.length > 0
  } else {
    const record = contentBySlug.get(informationRoutes[path.slice(1)])
    if (record) {
      body += sections(readBody(record))
      modified = record.updated_at
    }
    if (['/grievance-redressal','/legal-information','/contact-us'].includes(path)) body += companyBlock()
    if (path === '/grievance-redressal') body += sections(policies['grievance-redressal'].sections)
    if (path === '/legal-information') body += `<nav aria-label="Policies">${Object.entries(policies).filter(([name]) => name!=='legal-information').map(([name,page]) => link('/'+name,page.title)).join(' ')}</nav>`
    if (!record && path === '/saree-care') body += '<p>Air-dry and store sarees in a dry, breathable cover. Follow the care label for the specific fabric and any embellishments.</p>'
    if (!record && path === '/size-guide') body += '<p>Measure around the fullest part of the bust with a flexible tape and compare the result with the size information for your selected blouse.</p>'
  }
  add(path,details,body,{modified,index})
}

for (const [key,page] of Object.entries(policies)) {
  const path = '/'+key
  if (snapshotRoutes.has(path)) continue
  const record = contentBySlug.get(informationRoutes[key])
  const approved = record?.body?.legal_reviewed === true
  const heading = approved ? record.title : page.title
  const description = record?.seo_description || page.intro
  const previous = record && !/placeholder|requires (business and )?legal approval/i.test(record.excerpt ?? '') ? readBody(record) : []
  const body = `<p>${text(config.brand)} is a brand owned and operated by ${text(config.legalName)}, hereinafter referred to as the Company.</p>
    ${approved ? '' : '<p>Draft policy under legal review.</p>'}`
    + sections(approved || previous.length ? previous : page.sections)
  add(path,{ heading,title:record?.seo_title || undefined,description },body,{ modified:record?.updated_at,index:approved })
}

for (const [path,[heading,title,description]] of Object.entries(config.categories)) {
  const items = categoryStock(path).slice(0,24)
  const modified = [categories.find(item => categoryPath(item.slug) === path)?.updated_at,...items.map(item=>item.updatedAt)].filter(Boolean).sort().at(-1)
  add(path,{heading,title,description},`<p>${text(description)}</p>${cardGrid(items)}`,{ category:true,items,modified,type:'categories' })
}
for (const category of categories) {
  const path = categoryPath(category.slug)
  if (snapshotRoutes.has(path)) continue
  const description = textSummary(category.description) || `Explore ${category.name.toLowerCase()} from Factory1800 and discover pieces to style with the collection.`
  const items = (byCategory.get(category.id) ?? []).slice(0,24)
  add(path,{heading:category.name,description},`<p>${text(description)}</p>${cardGrid(items)}`,{
    category:true,items,modified:[category.updated_at,...items.map(item=>item.updatedAt)].filter(Boolean).sort().at(-1),type:'categories',index:items.length>0,
  })
}

for (const product of products) {
  const category = categories.find(item => item.id===product.categoryId)
  const path = '/products/'+product.slug
  const categoryUrl = categoryPath(category?.slug ?? product.category)
  const breadcrumbs = [{name:'Home',path:'/'}, {name:product.category || 'The Collection',path:snapshotRoutes.has(categoryUrl)?categoryUrl:'/products'},
    {name:product.name,path}]
  const representative = product.variants?.find(variant => variant.available) ?? product.variants?.[0]
  const displayPrice = representative?.price ?? product.price
  const description = product.seoDescription || productDescription(product)
  const facts = [product.fabric,product.colour,product.occasion].filter(Boolean)
  add(path,{
    heading:product.name,title:product.seoTitle ? product.seoTitle.replace(/\s*\|\s*Factory1800$/i,'')+' | '+config.brand : undefined,
    description,image:product.images?.[0],type:'product',
  }, `<div class="seo-product">${product.images?.[0] ? `<img src="${text(safeImage(product.images[0]))}" alt="${text(product.imageAlts?.[0] || product.name)}" width="640" height="800" fetchpriority="high">` : ''}
    <div><p>${text(textSummary(product.description) || description)}</p>${facts.length ? `<p>${text(facts.join(' · '))}</p>` : ''}
      ${Number.isFinite(displayPrice) ? `<p>${text(new Intl.NumberFormat('en-IN',{style:'currency',currency:'INR'}).format(displayPrice))}</p>` : ''}
      <p>${product.available ? 'In stock' : 'Out of stock'}</p>${representative?.sku ? `<p>SKU ${text(representative.sku)}</p>` : ''}</div></div>`,
    { product, breadcrumbs, modified:product.updatedAt,type:'products' })
}

for (const [path,heading] of Object.entries(config.privatePages)) add(path,{heading,description:''},'',{index:false,type:'private'})
add('/not-found',{heading:'Page not found',description:''},'<p>The page is unavailable.</p>',{index:false,type:'error'})

const nav = Object.entries(config.navigation).map(([path,name]) => link(path,name)).join('')
const canonicalTags = route => {
  const { meta,schema } = route
  const tags = Object.entries(headFields(meta)).flatMap(([key,value]) => value === undefined ? [] :
    [`<meta ${key.startsWith('og:')?'property':'name'}="${key}" content="${text(value)}">`]).join('\n')
  const settingIcon = settings.favicon ? safeImage(settings.favicon) : null
  return `<title>${text(meta.title)}</title>\n${tags}\n<link rel="canonical" href="${text(meta.canonical)}">
    <link rel="icon" data-site-icon href="${settingIcon?.endsWith('.png')?text(settingIcon):'/favicon-96x96.png'}" type="image/png"${settingIcon?.endsWith('.png')?'':' sizes="96x96"'}>
    ${meta.path==='/'&&heroStem?`<link rel="preload" as="image" type="image/avif"
      imagesrcset="/images/optimized/${heroStem}-640.avif 640w, /images/optimized/${heroStem}-1280.avif 1280w" imagesizes="100vw">`:''}
    ${schema ? `<script data-fact18-schema type="application/ld+json">${json(schema)}</script>` : ''}`
}
const firstBanner = banners[0]
const bannerPath = firstBanner?.image_path
const heroImage = bannerPath?.startsWith('demo/') ? '/images/'+bannerPath.slice(5)
  : /^(?:https:\/\/|\/)/.test(bannerPath ?? '') ? bannerPath
    : bannerPath && snapshot.storageOrigin ? snapshot.storageOrigin+'/storage/v1/object/public/website-banners/'+bannerPath.split('/').map(encodeURIComponent).join('/')
      : '/images/hero.jpg'
const heroStem = /^\/images\/(hero(?:-[234])?)\.jpg$/.exec(heroImage)?.[1]
const heroSources = heroStem ? ['avif','webp'].map(format =>
  `<source type="image/${format}" srcset="/images/optimized/${heroStem}-640.${format} 640w, /images/optimized/${heroStem}-1280.${format} 1280w" sizes="100vw">`).join('') : ''
const hero = `<section class="hero"><picture>${heroSources}<img class="hero__image" src="${text(safeImage(heroImage,'/images/hero.jpg'))}"
  width="1672" height="941" alt="${text(firstBanner?.name || 'Factory1800 saree editorial')}" fetchpriority="high"></picture>
  <div class="hero__content"><span>${text(config.tagline)}</span><h1>Sarees, Ethnic Wear &amp;<br><em>Personalised Fashion</em></h1>
  ${firstBanner?.heading ? `<p class="hero__campaign">${text(textSummary(firstBanner.heading))}</p>` : ''}
  <p>${text(textSummary(firstBanner?.body || config.pages['/'][2]))}</p>
  <div class="hero__actions"><a class="button button--primary" href="/sarees">Explore sarees</a>
  <a class="button button--outline" href="/products">View the collection</a></div></div></section>`
const render = (route, renderBody = true) => {
  const crumbs = route.crumbs.length > 1 ? `<nav class="store-breadcrumb" aria-label="Breadcrumb"><ol>${route.crumbs.map((crumb,index) =>
    `<li>${index === route.crumbs.length-1 ? `<span aria-current="page">${text(crumb.name)}</span>` : link(crumb.path,crumb.name)}</li>`).join('')}</ol></nav>` : ''
  const body = renderBody ? `<div id="prerendered-storefront">
    <header class="seo-header">${link('/',config.brand)}<nav aria-label="Main navigation">${nav}</nav></header>
    ${route.meta.path === '/' ? `<main>${hero}${route.body}</main>`
      : `<main class="shell seo-main">${crumbs}<h1>${text(route.meta.heading)}</h1>${route.body}</main>`}
    <footer class="seo-footer shell"><div class="seo-footer-contact">
      <div>${link('/legal-information',config.legalName)} · ${link('/contact-us','Contact Us')}</div>
      ${supportLink ? `<div class="footer-support"><h3>Customer Support Mobile</h3>${supportLink}</div>` : ''}
    </div>${footerSocials.length ? `<nav class="footer-socials" aria-label="Social media">${footerSocials.join('')}</nav>` : ''}</footer>
    </div>` : ''
  const seed = route.type === 'error' || !renderBody ? '' :
    `<script id="storefront-initial-data" type="application/json">${json(storefrontSeed(route,snapshot,categoryStock))}</script>`
  return template.replace('<!-- SEO:HEAD --><!-- /SEO:HEAD -->',() => '<!-- SEO:HEAD -->'+canonicalTags(route)+'<!-- /SEO:HEAD -->')
    .replace('<!-- SEO:BODY --><!-- /SEO:BODY -->',() => '<!-- SEO:BODY -->'+body+seed+'<!-- /SEO:BODY -->')
}
const redirects = {...config.redirects}
for (const [from,to] of Object.entries(settings.redirects ?? {})) {
  if (!href.test(from.slice(1)) || !from.startsWith('/') || !snapshotRoutes.has(to) || from === to || snapshotRoutes.has(from) ||
    Object.hasOwn(config.redirects,from) || /^\/(admin|seller|account|vendor|auth)(\/|$)/.test(from)) throw new Error('Invalid SEO redirect: '+from)
  redirects[from]=to
}
const redirectRules = Object.entries(redirects).map(([from,to]) => `RewriteRule ^${from.slice(1)}$ ${to} [R=301,END]`).join('\n')
async function put(path,value) {
  const destination=join(dist,path)
  await mkdir(dirname(destination),{recursive:true})
  await writeFile(destination,value)
}
await Promise.all(['__pages','__errors'].map(path => rm(join(dist,path),{recursive:true,force:true})))
for (const [path,route] of snapshotRoutes) {
  if (path==='/not-found') {
    await put('__errors/404.html',render(route))
  } else await put(fileOf(path),render(route,route.type!=='private'))
}
const privateRoute = snapshotRoutes.get('/admin/login')
await put('__pages/app.html',render(privateRoute,false))
await put('.htaccess',hosting.replace('# GENERATED REDIRECTS',() => redirectRules))

const declaration = '<?xml version="1.0" encoding="UTF-8"?>'
const urlset = (entries,images) => declaration+`\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9"${images?' xmlns:image="http://www.google.com/schemas/sitemap-image/1.1"':''}>\n`
  + entries.map(route => `<url><loc>${text(route.meta.canonical)}</loc>${
    route.modified ? `<lastmod>${route.modified}</lastmod>` : ''}${images ? route.images.map(image =>
      `<image:image><image:loc>${text(image)}</image:loc></image:image>`).join('') : ''}</url>`).join('\n')+'\n</urlset>\n'
for (const file of await readdir(dist)) if (/^sitemap-(?:pages|categories|products|images)-\d+\.xml$/.test(file)) await rm(join(dist,file))
const sitemapNames = []
const indexable = [...snapshotRoutes.values()].filter(route => !route.meta.noindex)
for (const type of ['pages','categories','products','images']) {
  const entries = indexable.filter(route => type === 'images' ? route.images.length : route.type===type)
  for (let i=0;i<Math.max(entries.length,1);i+=5000) {
    const name='sitemap-'+type+(i?'-'+(i/5000+1):'')+'.xml'
    await put(name,urlset(entries.slice(i,i+5000),type==='images'))
    if(entries.length)sitemapNames.push(name)
  }
}
await put('sitemap.xml',declaration+'\n<sitemapindex xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'+
  sitemapNames.map(name => '<sitemap><loc>'+url('/'+name)+'</loc></sitemap>').join('\n')+'\n</sitemapindex>\n')
await put('robots.txt',`User-agent: *\nAllow: /\nSitemap: ${url('/sitemap.xml')}\n`)

const duplicates = (read) => {
  const groups = new Map()
  for (const route of indexable) {
    const value=read(route.meta).toLowerCase()
    if (value) groups.set(value,[...(groups.get(value)??[]),route.meta.path])
  }
  return [...groups.values()].filter(group => group.length>1)
}
const brokenLinks = [...snapshotRoutes.entries()].flatMap(([from,route]) => [...route.body.matchAll(/href="(\/[^"?#]*)/g)]
  .map(([,target])=>target).filter(target=>!snapshotRoutes.has(target) && !Object.hasOwn(redirects,target))
  .map(target=>from+' → '+target))
const audit = {
  generatedAt:new Date().toISOString(), source:snapshot.source,
  publicUrls:[...snapshotRoutes.values()].filter(route => route.type!=='private'&&route.type!=='error').length,
  indexableUrls:indexable.length, prerenderedUrls:[...snapshotRoutes.values()].filter(route => route.type!=='private'&&route.type!=='error').length,
  products: products.length, redirects, duplicateTitles:duplicates(meta=>meta.title), duplicateDescriptions:duplicates(meta=>meta.description),
  brokenLinks,
  missingMetadata:indexable.filter(route=>!route.meta.title || !route.meta.description).map(route=>route.meta.path),
  missingImageAlt:products.flatMap(product=>(product.imageAlts??[]).flatMap((alt,index)=>alt?.trim()?[]:[{slug:product.slug,image:index+1}])),
  routes:[...snapshotRoutes.values()].map(route=>({ path:route.meta.path,title:route.meta.title,description:route.meta.description,
    canonical:route.meta.canonical,noindex:route.meta.noindex,type:route.type })),
}
if (process.env.SEO_REPORT_PATH) await writeFile(process.env.SEO_REPORT_PATH,JSON.stringify(audit,null,2)+'\n')
await put('seo-status.json',JSON.stringify({
  generatedAt:audit.generatedAt,source:audit.source,publicUrls:audit.publicUrls,indexableUrls:audit.indexableUrls,
  products:audit.products,missingMetadata:audit.missingMetadata,duplicateTitles:audit.duplicateTitles,
  duplicateDescriptions:audit.duplicateDescriptions,brokenLinks:audit.brokenLinks,missingImageAlt:audit.missingImageAlt,
},null,2)+'\n')
console.log(`SEO: ${audit.indexableUrls} indexable URLs, ${audit.prerenderedUrls} public snapshots, ${audit.products} catalogue products (${snapshot.source}).`)

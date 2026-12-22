import { expect, test } from '@playwright/test'

test.beforeEach(async ({ page }) => {
  if (process.env.E2E_ENVIRONMENT !== 'mock') return
  const categories = ['sarees', 'blouses', 'jewellery', 'accessories', 'saree-essentials']
  const products = [
    { id:'21800000-0000-4000-8000-000000000001', name:'Fixture silk saree', slug:'fixture-silk-saree', category:'Sarees' },
    { id:'21800000-0000-4000-8000-000000000002', name:'Fixture blouse', slug:'fixture-blouse', category:'Blouses' },
  ].map((product,index) => ({
    ...product, price:180000, fabric:'Soft Silk', colour:'Blue', images:[{ path:'/images/product-1.webp',alt:product.name }],
    variants:[
      {id:`21800000-0000-4000-8000-0000000001${index}1`,sku:`FIXTURE-${index}-M`,price:180000,available:true,size:'M',colour:'Blue'},
      {id:`21800000-0000-4000-8000-0000000001${index}2`,sku:`FIXTURE-${index}-L`,price:180000,available:false,size:'L',colour:'Blue'},
    ],
  }))
  await page.route('https://*.supabase.co/**', async route => {
    const endpoint = new URL(route.request().url()).pathname.split('/').at(-1)
    let result: unknown = []
    if (endpoint === 'categories') result = categories.map((slug, index) => ({
      id:slug, slug, name:slug.charAt(0).toUpperCase()+slug.slice(1).replaceAll('-', ' '), sort_order:index, image_path:null,
    }))
    if (endpoint === 'banners') result = [
      'The signature collection', 'The heritage silk edit', 'The modern classics', 'The celebration edit', 'footer',
    ].map((placement,index) => ({
      id:`banner-${index}`, name:`Fixture banner ${index+1}`,
      image_path:index===0?'/images/hero.jpg':index<4?`/images/hero-${index+1}.jpg`:'/images/product-1.webp',
      placement,
    }))
    if (endpoint === 'navigation_menus') result = [
      {menu_key:'primary',label:'Sarees',url:'/sarees'},
      {menu_key:'primary',label:'Custom Studio',url:'/custom-studio'},
      {menu_key:'primary',label:'Complete the Look',url:'/complete-the-look'},
    ]
    if (endpoint === 'bundle_items') result = products.map((product,index) => ({
      bundle_id:'fixture-look', product_id:product.id, sort_order:index,
    }))
    if (endpoint === 'product_bundles') result = [{id:'fixture-look', name:'Fixture look', status:'published'}]
    if (endpoint === 'search_catalog') {
      const query = route.request().postDataJSON()
      const items = products.filter(product =>
        (!query.p_slug || product.slug === query.p_slug) &&
        (!query.p_ids || query.p_ids.includes(product.id)) &&
        (!query.p_category || product.category.toLowerCase() === query.p_category.toLowerCase()) &&
        (!query.p_query || product.name.toLowerCase().includes(query.p_query.toLowerCase())))
      result = {items, total:items.length, page:1, pageSize:query.p_page_size}
    }
    await route.fulfill({json:result})
  })
})

test('published homepage loads published navigation and hero content for a clean visitor',async({page})=>{
  const failedRequests:string[]=[]
  const consoleErrors:string[]=[]
  page.on('requestfailed',(request)=>failedRequests.push(`${request.method()} ${request.url()}`))
  page.on('response',(response)=>{if(response.status()>=400)failedRequests.push(`${response.status()} ${response.url()}`)})
  page.on('console',(message)=>{if(message.type()==='error')consoleErrors.push(message.text())})
  await page.goto('/')
  await expect(page.getByText('Featured collections are being prepared.')).toHaveCount(0)
  await expect(page.locator('.hero')).toBeVisible()
  await expect(page.locator('.hero__image')).toHaveAttribute('src','/images/hero.jpg')
  await expect(page.getByRole('navigation',{name:'Primary navigation'}).getByRole('link',{name:'Custom Studio'})).toBeVisible()
  await expect(page.locator('.desktop-nav')).toContainText('Complete the Look')
  await expect(page.locator('.hero__dots button')).toHaveCount(4)
  const hero=page.getByRole('region',{name:'Featured Factory1800 collections'})
  await hero.getByRole('button',{name:'Pause hero slideshow'}).click()
  for (let index=0;index<4;index++) {
    await hero.getByRole('button',{name:new RegExp(`^Show slide ${index+1}:`)}).click()
    const path=index===0?'/images/hero.jpg':`/images/hero-${index+1}.jpg`
    const img=hero.locator(`img[src="${path}"]`)
    await expect(img).toBeVisible()
    await expect.poll(()=>img.evaluate((image:HTMLImageElement)=>image.naturalWidth)).toBeGreaterThan(0)
  }
  expect(failedRequests).toEqual([])
  expect(consoleErrors).toEqual([])
})

test('all public routes render and protected customer routes redirect to login',async({page})=>{
  const consoleErrors:string[]=[]
  page.on('console',(message)=>{if(message.type()==='error')consoleErrors.push(message.text())})
  const publicRoutes=['/','/products','/sarees','/blouses','/jewellery','/accessories','/saree-essentials','/new-arrivals','/bestsellers','/occasion','/fabric','/complete-the-look','/custom-studio','/custom-studio/customise','/custom-studio/create-design','/custom-studio/request','/custom-studio/confirmation','/search','/wishlist','/cart','/about','/contact','/faqs','/shipping','/returns','/privacy','/terms','/saree-care','/size-guide','/cancellation','/login','/register','/forgot-password']
  for(const route of publicRoutes){consoleErrors.length=0;await page.goto(route);await expect(page.getByText('Preparing the edit…')).toBeHidden();await expect(page.locator('body')).not.toContainText('Page not found');expect(consoleErrors.filter((message)=>message.includes('Maximum update depth')),`React render loop on ${route}`).toEqual([])}
  for(const route of ['/account','/checkout','/track-order']){await page.goto(route);await expect(page).toHaveURL(/\/login/)}
})

test('3. product search, filtering and sorting use catalogue data',async({page})=>{
  await page.goto('/search?q=saree')
  await expect(page.getByRole('heading',{name:'Find your piece'})).toBeVisible()
  await expect(page.locator('.search-page').getByText(/results for/)).toBeVisible()
  await page.goto('/products')
  await page.getByLabel('Sort by').selectOption('low')
  await expect(page).toHaveURL(/sort=low/)
})

test('4. product variant selection is available on product details',async({page})=>{
  await page.goto('/products')
  const first=page.locator('.product-card a').first()
  await expect(first).toBeVisible()
  await first.click()
  await expect(page.locator('.pdp-info h1')).toBeVisible()
  const size=page.locator('.size-options button:not([disabled])').first()
  if(await size.count())await size.click()
  await expect(page.getByRole('button',{name:/Add to bag/}).first()).toBeEnabled()
})

test('5. guest wishlist persists across reloads',async({page})=>{
  await page.goto('/products')
  const save=page.locator('.product-card .wishlist-button').first()
  await expect(save).toBeVisible()
  await save.click()
  await page.reload()
  await expect(page.locator('.product-card .wishlist-button.is-saved').first()).toBeVisible()
})

test('6. guest shopping bag persists across reloads',async({page})=>{
  await page.goto('/products')
  await page.locator('.product-card a').first().click()
  await page.getByRole('button',{name:/Add to bag/}).first().click()
  await page.reload()
  await expect(page.getByRole('button',{name:/Bag with [1-9]/})).toBeVisible()
})

test('7. Complete the Look loads server-configured bundle choices',async({page})=>{
  await page.goto('/complete-the-look')
  await expect(page.getByRole('heading',{name:'Complete the Look'})).toBeVisible()
  await expect(page.locator('.look-builder')).toBeVisible()
  await expect(page.locator('.look-builder__choices article').first()).toBeVisible()
})

test('homepage category cards load five working images and valid destinations',async({page})=>{
  const failedImages:string[]=[]
  page.on('response',(response)=>{if(response.request().resourceType()==='image'&&!response.ok())failedImages.push(`${response.status()} ${response.url()}`)})
  await page.goto('/')
  const section=page.locator('.category-section')
  await section.scrollIntoViewIfNeeded()
  await expect(section.locator('.category-tile')).toHaveCount(5)
  const expected=['/sarees','/blouses','/jewellery','/accessories','/saree-essentials']
  for(let index=0;index<expected.length;index++){
    const card=section.locator('.category-tile').nth(index)
    await expect(card).toHaveAttribute('href',expected[index])
    const image=card.locator('img')
    await expect(image).toBeVisible()
    await expect.poll(()=>image.evaluate((node:HTMLImageElement)=>node.complete&&node.naturalWidth>0)).toBe(true)
    await expect(image).toHaveAttribute('src',/(?:\/images\/product-[13567]\.webp|supabase\.co\/storage\/v1\/object\/public\/category-images\/)/)
  }
  expect(failedImages).toEqual([])
})

test('17. unauthorised users cannot access admin routes',async({page})=>{
  for(const route of ['/admin','/admin/dashboard','/admin/products','/admin/categories','/admin/subcategories','/admin/collections','/admin/inventory','/admin/orders','/admin/customers','/admin/complete-look','/admin/coupons','/admin/banners','/admin/content','/admin/reviews','/admin/returns','/admin/newsletters','/admin/enquiries','/admin/audit-logs','/admin/reports','/admin/settings','/admin/profile']){await page.goto(route);await expect(page).toHaveURL(/\/admin\/login/)}
  await expect(page.getByRole('heading',{name:'Welcome back.'})).toBeVisible()
})

for(const viewport of [{name:'mobile',width:390,height:844},{name:'desktop',width:1440,height:900}]){
  test(`admin login is styled and usable at ${viewport.name} width`,async({page},testInfo)=>{
    await page.setViewportSize({width:viewport.width,height:viewport.height})
    await page.goto('/admin/login')
    await expect(page.getByRole('heading',{name:'Welcome back.'})).toBeVisible()
    await expect(page.getByLabel('Email address')).toBeVisible()
    await expect(page.getByLabel('Password')).toBeVisible()
    await expect(page.getByRole('button',{name:/Sign in to admin/})).toBeVisible()
    await page.waitForTimeout(250)
    const layout=await page.locator('.admin-login').evaluate((element)=>getComputedStyle(element).display)
    expect(layout).toBe('grid')
    const overflow=await page.evaluate(()=>document.documentElement.scrollWidth-document.documentElement.clientWidth)
    expect(overflow).toBeLessThanOrEqual(1)
    await page.screenshot({path:testInfo.outputPath(`admin-login-${viewport.name}.png`),fullPage:true})
  })
}

test('public and private pages expose appropriate SEO directives',async({page})=>{
  await page.goto('/products')
  await expect(page.locator('meta[name="robots"]')).toHaveAttribute('content','index, follow, max-image-preview:large')
  await expect(page.locator('link[rel="canonical"]')).toHaveAttribute('href',/\/products$/)
  await page.goto('/cart')
  await expect(page.locator('meta[name="robots"]')).toHaveAttribute('content','noindex, follow')
})

for(const viewport of [{name:'mobile',width:320,height:740},{name:'tablet',width:768,height:900},{name:'desktop',width:1440,height:900}]){
  test(`storefront has no horizontal overflow at ${viewport.name} width`,async({page},testInfo)=>{
    await page.setViewportSize({width:viewport.width,height:viewport.height})
    await page.goto('/')
    await expect(page.getByText('Preparing the edit…')).toBeHidden()
    await expect(page.locator('.site-header')).toBeVisible()
    await expect(page.locator('.category-section .category-tile')).toHaveCount(5)
    await page.evaluate(async()=>{for(let y=0;y<document.documentElement.scrollHeight;y+=window.innerHeight){window.scrollTo(0,y);await new Promise((resolve)=>setTimeout(resolve,50))}window.scrollTo(0,0)})
    await expect.poll(()=>page.locator('.category-section img').evaluateAll((images:HTMLImageElement[])=>images.length===5&&images.every((image)=>image.complete&&image.naturalWidth>0))).toBe(true)
    await expect(page.locator('.resilient-image.is-unavailable')).toHaveCount(0)
    const overflow=await page.evaluate(()=>document.documentElement.scrollWidth-document.documentElement.clientWidth)
    expect(overflow).toBeLessThanOrEqual(1)
    await page.screenshot({path:testInfo.outputPath(`home-${viewport.name}.png`),fullPage:true})
  })
}

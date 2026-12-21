import { expect, test, type Page } from '@playwright/test'

const projectRef = process.env.E2E_SUPABASE_REF ?? 'xfrrpvwaenbagwdguxbn'
const user = {
  id: '00000000-0000-4000-8000-000000000018',
  aud: 'authenticated',
  role: 'authenticated',
  email: 'admin@example.test',
  app_metadata: {},
  user_metadata: { full_name: 'FACT18 Administrator' },
  created_at: '2026-12-01T00:00:00.000Z',
}

function token() {
  const encode = (value: object) => Buffer.from(JSON.stringify(value)).toString('base64url')
  return `${encode({ alg: 'none', typ: 'JWT' })}.${encode({ sub: user.id, role: 'authenticated', aal: 'aal2', exp: Math.floor(Date.now() / 1000) + 3600 })}.signature`
}

async function mockAdmin(page: Page) {
  await page.addInitScript(({ key, session }) => localStorage.setItem(key, JSON.stringify(session)), {
    key: `sb-${projectRef}-auth-token`,
    session: { access_token: token(), refresh_token: 'test-refresh', expires_in: 3600, expires_at: Math.floor(Date.now() / 1000) + 3600, token_type: 'bearer', user },
  })
  await page.route('https://*.supabase.co/**', async (route) => {
    const url = new URL(route.request().url())
    const path = url.pathname
    let body: unknown = []
    if (path.endsWith('/auth/v1/user')) body = user
    else if (path.endsWith('/rest/v1/rpc/get_my_roles')) body = ['admin']
    else if (path.endsWith('/rest/v1/rpc/get_my_permissions')) body = ['catalog.manage', 'inventory.manage']
    else if (path.endsWith('/rest/v1/categories')) body = [
      { id: 'cat-sarees', name: 'Sarees', slug: 'sarees', parent_id: null },
      { id: 'cat-bridal', name: 'Bridal Sarees', slug: 'bridal', parent_id: 'cat-sarees' },
      { id: 'cat-blouses', name: 'Blouses', slug: 'blouses', parent_id: null },
    ]
    else if (path.endsWith('/rest/v1/fabrics')) body = [{ id: 'fabric-1', name: 'Kanjivaram silk', slug: 'kanjivaram-silk' }]
    else if (path.endsWith('/rest/v1/occasions')) body = [{ id: 'occasion-1', name: 'Wedding', slug: 'wedding' }]
    else if (path.endsWith('/rest/v1/colours')) body = [{ id: 'colour-1', name: 'Vermilion', slug: 'vermilion', hex_code: '#9B1C31' }]
    else if (path.endsWith('/rest/v1/sizes')) body = [{ id: 'size-1', name: 'Free size', code: 'FS', sort_order: 1 }]
    else if (path.endsWith('/rest/v1/collections')) body = [{ id: 'collection-1', name: 'Wedding Collection', slug: 'wedding-collection', status: 'published' }]
    await route.fulfill({ status: 200, contentType: 'application/json', headers: { 'Content-Range': '0-0/1' }, body: JSON.stringify(body) })
  })
}

test('the editor generates and saves a distinct SKU for each new variant', async ({ page }) => {
  await mockAdmin(page)
  let product: Record<string, unknown> | undefined
  const variants: Array<{ id: string; sku: string }> = []
  await page.route('**/rest/v1/**', async route => {
    const request = route.request()
    const { pathname, searchParams } = new URL(request.url())
    if(pathname.endsWith('/rpc/save_catalogue_product')) {
      const {body}=request.postDataJSON()
      product={...body.product,id:'saved-saree',updated_at:'2026-12-21T12:00:00Z'}
      variants.push(...body.variants.map((variant:object,index:number)=>({...variant,id:`variant-${index+1}`})))
      return route.fulfill({json:'saved-saree'})
    }
    if (pathname.endsWith('/products')) {
      if (request.method() !== 'GET') {
        product = { ...product, ...request.postDataJSON(), id: 'saved-saree' }
        return route.fulfill({ json: product })
      }
      if (searchParams.get('id')?.startsWith('eq.')) return route.fulfill({ json: product })
      return route.fulfill({ json: [] })
    }
    if (pathname.endsWith('/product_variants')) {
      if (request.method() === 'POST') {
        const variant = { ...request.postDataJSON(), id: `variant-${variants.length + 1}` }
        variants.push(variant)
        return route.fulfill({ json: variant })
      }
      return route.fulfill({ json: variants })
    }
    if (pathname.endsWith('/rpc/catalog_vendor_manages_stock')) return route.fulfill({ json: false })
    return route.fallback()
  })

  await page.goto('/admin/products/new')
  const name = page.getByLabel(/^Product name/)
  const category = page.getByRole('combobox', { name: /^Category/ })
  const sku = page.getByLabel(/^SKU/)
  await name.fill('Rose Evening Saree')
  await expect(sku).toHaveValue('')
  await category.selectOption('cat-sarees')
  await expect(sku).toHaveValue(/^SAREES-ROSE-EVENING-SAREE-[0-9A-F]{12}$/)
  const firstSku = await sku.inputValue()
  await category.selectOption('cat-blouses')
  await expect(sku).toHaveValue(firstSku.replace(/^SAREES-/, 'BLOUSES-'))
  await category.selectOption('cat-sarees')
  await page.getByRole('button', { name: 'Add variant' }).click()
  const secondSku = page.getByLabel('Variant 2 SKU')
  await expect(secondSku).toHaveValue(/^SAREES-ROSE-EVENING-SAREE-[0-9A-F]{12}$/)
  const generatedSecond = await secondSku.inputValue()
  expect(generatedSecond).not.toBe(firstSku)

  await page.reload()
  await expect(sku).toHaveValue(firstSku)
  await expect(secondSku).toHaveValue(generatedSecond)
  await secondSku.fill('manual-sku')
  await name.fill('Rose Evening Silk Saree')
  await expect(secondSku).toHaveValue('MANUAL-SKU')
  const updatedSku = firstSku.replace('EVENING-SAREE', 'EVENING-SILK-SAREE')
  await expect(sku).toHaveValue(updatedSku)
  await page.getByRole('button', { name: 'Save draft' }).click()
  await expect(page).toHaveURL(/\/admin\/products\/saved-saree\/edit$/)
  expect(variants.map(variant => variant.sku)).toEqual([updatedSku, 'MANUAL-SKU'])
  await name.fill('Renamed saree')
  await expect(sku).toHaveValue(updatedSku)
})

test('unsaved product details and selected images survive switching admin pages', async ({ page }) => {
  await mockAdmin(page)
  await page.goto('/admin/products/new')
  const name = page.getByLabel(/^Product name/)
  const slug = page.getByLabel(/^Product slug/)
  const category = page.getByRole('combobox', { name: /^Category/ })
  await name.fill('Rose evening saree')
  await slug.fill('rose-evening-saree-custom')
  await category.selectOption('cat-sarees')
  await page.getByRole('textbox', { name: 'Short description', exact: false }).fill('Hand-finished border')
  await page.locator('.admin-product-dropzone input[type=file]').setInputFiles(['public/images/product-5.jpg', 'public/images/product-6.jpg'])

  const otherTab = await page.context().newPage()
  await otherTab.bringToFront()
  await page.bringToFront()
  await otherTab.close()
  await expect(name).toHaveValue('Rose evening saree')

  await page.getByRole('navigation', { name: 'Admin navigation' }).getByRole('link', { name: 'Products', exact: true }).click()
  await page.getByRole('link', { name: 'Add product' }).click()
  await expect(name).toHaveValue('Rose evening saree')
  await expect(slug).toHaveValue('rose-evening-saree-custom')
  await expect(category).toHaveValue('cat-sarees')
  await expect(page.getByRole('textbox', { name: 'Short description', exact: false })).toHaveValue('Hand-finished border')
  const previews = page.locator('.admin-product-image-card.is-pending img')
  await expect(previews).toHaveCount(2)
  await expect.poll(() => previews.evaluateAll(images => images.every(image => image instanceof HTMLImageElement && image.naturalWidth > 0))).toBe(true)

  await page.reload()
  await expect(name).toHaveValue('Rose evening saree')
  await name.fill('Updated rose evening saree')
  await expect(slug).toHaveValue('rose-evening-saree-custom')
  page.once('dialog', dialog => dialog.accept())
  await page.getByRole('button', { name: 'Cancel', exact: true }).click()
  await page.getByRole('link', { name: 'Add product' }).click()
  await expect(name).toHaveValue('')
})

test('single-page product editor is usable on desktop', async ({ page }, testInfo) => {
  await mockAdmin(page)
  await page.setViewportSize({ width: 1440, height: 1000 })
  await page.goto('/admin/products/new')
  await expect(page.getByRole('heading', { name: 'Add product' })).toBeVisible()
  await expect(page.getByText('Basic information', { exact: true })).toBeVisible()
  await expect(page.getByText('Product organisation', { exact: true })).toBeVisible()
  await expect(page.getByText('Product images', { exact: true })).toBeVisible()
  await expect(page.getByText('Pricing', { exact: true })).toBeVisible()
  await page.screenshot({ path: testInfo.outputPath('product-editor-desktop.png'), fullPage: true })
})

test('single-page product editor is usable on mobile', async ({ page }, testInfo) => {
  await mockAdmin(page)
  await page.setViewportSize({ width: 390, height: 844 })
  await page.goto('/admin/products/new')
  const heading = page.getByRole('heading', { name: 'Add product' })
  await expect(heading).toBeVisible()
  await expect(page.locator('.admin-main')).toHaveCSS('width', '390px')
  const headingBox = await heading.boundingBox()
  expect(headingBox?.x).toBeGreaterThanOrEqual(0)
  expect(headingBox?.x).toBeLessThan(390)
  expect(headingBox?.y).toBeGreaterThanOrEqual(0)
  expect(headingBox?.y).toBeLessThan(844)
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true)
  await page.screenshot({ path: testInfo.outputPath('product-editor-mobile.png'), fullPage: false })
})


test('failed image upload leaves the product save unsubmitted and retryable',async({page})=>{
  await mockAdmin(page)
  let uploads=0
  let saves=0
  await page.route('**/storage/v1/object/product-images/**',async route=>{
    uploads+=1
    if(uploads===1)return route.fulfill({status:422,json:{message:'Fixture upload rejected'}})
    return route.fulfill({json:{Key:'fixture-image'}})
  })
  await page.route('**/rest/v1/rpc/save_catalogue_product',async route=>{
    saves+=1
    await route.fulfill({json:'saved-with-image'})
  })
  await page.goto('/admin/products/new')
  await page.getByLabel(/^Product name/).fill('Image Recovery Saree')
  await page.getByRole('combobox',{name:/^Category/}).selectOption('cat-sarees')
  await page.locator('.admin-product-dropzone input[type=file]').setInputFiles('public/images/product-5.jpg')
  await page.getByRole('button',{name:'Save draft'}).click()
  await expect(page.getByText('Fixture upload rejected',{exact:false})).toBeVisible()
  expect(saves).toBe(0)
  await expect(page.locator('.admin-product-image-card.is-pending')).toHaveCount(1)
  await page.getByRole('button',{name:'Save draft'}).click()
  await expect(page).toHaveURL(/saved-with-image\/edit$/)
  expect(saves).toBe(1)
})

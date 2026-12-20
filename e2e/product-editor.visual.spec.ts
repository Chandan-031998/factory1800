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

test('unsaved product details and selected images survive switching admin pages', async ({ page }) => {
  await mockAdmin(page)
  await page.goto('/admin/products/new')
  const name = page.getByLabel(/^Product name/)
  const slug = page.getByLabel(/^Product slug/)
  const category = page.getByLabel('Category', { exact: false }).first()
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

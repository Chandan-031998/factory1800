import { expect, test } from '@playwright/test'
import axe from 'axe-core'

const studio = '/custom-studio'
const product = {
  id: 'studio-blouse-id', externalId: 'BLOUSE-TEST', slug: 'studio-test-blouse', name: 'Studio test blouse',
  category: 'Blouses', subcategory: 'Occasion blouse', fabric: 'Soft Silk', occasion: 'Wedding',
  colour: 'Burgundy', description: 'A silk blouse.', care: '', price: 250000, originalPrice: null,
  images: [{ path: '/images/product-3.jpg', alt: 'Silk blouse' }], collection: 'Occasion',
  variants: [{ id: 'variant-m', sku: 'BLOUSE-TEST-M', title: null, price: 290000, originalPrice: null, size: 'M', colour: 'Burgundy', colourHex: '#760f2b', available: true }],
  matchingIds: [], isNew: false, isBestseller: false,
}
const navigation = [
  ['Home','/'], ['Sarees','/sarees'], ['Blouses','/blouses'], ['Jewellery','/jewellery'], ['Accessories','/accessories'],
  ['Saree Essentials','/saree-essentials'], ['Complete the Look','/complete-the-look'], ['Shop by Occasion','/occasion'],
].map(([label, url]) => ({ label, url, parent_id: null }))

const options = (...values: string[]) => values.map((value) => ({ value, label: value }))
const configuration = {
  enabled: true, maxAttachments: 10, maxQuantity: 10000,
  categories: [
    { id: 'blouses', label: 'Blouses', subcategories: ['Occasion blouse'], catalogue: { slug: 'blouses', label: 'Blouses' },
      fields: [
        { id: 'fit', label: 'Fit', type: 'select', options: options('Regular', 'Relaxed') },
        { id: 'fabric', label: 'Fabric', type: 'select', options: [{ value: 'Silk', label: 'Soft Silk' }, ...options('Cotton')] },
      ],
      measurements: [{ id: 'bust', label: 'Chest / bust', type: 'measurement' }] },
    { id: 'jewellery', label: 'Jewellery', subcategories: ['Earrings'], fields: [
      { id: 'material', label: 'Material', type: 'text' }, { id: 'colour', label: 'Colour', type: 'colour' },
      { id: 'engraving', label: 'Add engraving', type: 'checkbox' },
      { id: 'engravingDate', label: 'Engraving date', type: 'date', visibility: { field: 'engraving', value: true } },
    ] },
    ...['sarees', 'apparel', 'accessories'].map((id) => ({ id, label: id, fields: [], subcategories: [] })),
  ],
}

const customer = {
  id: '00000000-0000-4000-8000-000000000071', aud: 'authenticated', role: 'authenticated',
  email: 'studio@example.com', app_metadata: {}, user_metadata: {}, created_at: '2026-12-01T00:00:00Z',
}
const encode = (value: object) => Buffer.from(JSON.stringify(value)).toString('base64url')
const expires = Math.floor(Date.now() / 1000) + 3600
const session = {
  access_token: `${encode({ alg: 'none', typ: 'JWT' })}.${encode({ sub: customer.id, role: 'authenticated', aal: 'aal1', exp: expires })}.signature`,
  refresh_token: 'fixture', token_type: 'bearer', expires_at: expires, expires_in: 3600, user: customer,
}

test.beforeEach(async ({ page }) => {
  let saved: Record<string, unknown> | undefined
  const attachments: Record<string, unknown>[] = []
  await page.route('**/auth/v1/token?grant_type=password', (route) => route.fulfill({ json: session }))
  await page.route('**/auth/v1/user', (route) => route.fulfill({ json: customer }))
  await page.route('**/storage/v1/object/customisation-references/**', (route) => route.fulfill({ json: { Id: 'fixture', Key: 'fixture' } }))
  await page.route('**/storage/v1/object/sign/customisation-references/**', (route) =>
    route.fulfill({ json: { signedURL: '/object/sign/customisation-references/fixture?token=fixture' } }))
  await page.route('**/rest/v1/**', async (route) => {
    const { pathname: path, searchParams } = new URL(route.request().url())
    if (path.endsWith('/navigation_menus')) return route.fulfill({ json: navigation })
    if (path.endsWith('/rpc/customisation_configuration')) {
      return route.fulfill({ json: { ...configuration, productCategory: route.request().postDataJSON()?.product ? 'blouses' : null } })
    }
    if (path.endsWith('/rpc/customisation_catalogue_options')) return route.fulfill({ json: { items: [product], total: 1 } })
    if (path.endsWith('/rpc/customisation_save_draft')) {
      const { target, payload } = route.request().postDataJSON()
      saved = { id: target, customer_id: customer.id, draft: payload, draft_revision: target, status: 'draft', reference: null, created_at: '2026-12-12T12:00:00Z',
        design_specifications: {}, customisation_attachments: attachments, customisation_responses: [],
        customer_measurements: null, customisation_status_history: [] }
      return route.fulfill({ json: saved })
    }
    if (path.endsWith('/rpc/customisation_reserve_attachment')) {
      const { target, attachment, field, filename, mime, bytes } = route.request().postDataJSON()
      const file = { id: attachment, field_key: field, filename, mime_type: mime, byte_size: bytes,
        object_path: `${customer.id}/${target}/${attachment}`, cleanup_pending: false }
      attachments.push(file)
      return route.fulfill({ json: file })
    }
    if (path.endsWith('/rpc/customisation_submit')) {
      saved = { ...saved, reference: 'F18-CUS-000001', status: 'submitted', submitted_at: '2026-12-12T12:00:00Z',
        category_label: 'Jewellery', product_name: 'Wedding earrings', quantity: 2, draft: {}, design_specifications: {},
        customisation_attachments: attachments, customisation_responses: [], customer_measurements: null, customisation_status_history: [] }
      return route.fulfill({ json: saved })
    }
    if (path.endsWith('/rpc/customisation_update_status')) {
      saved = { ...saved, status: 'cancelled', draft: {} }
      return route.fulfill({ json: null })
    }
    if (path.endsWith('/customisation_requests')) {
      const ownsRequest = Boolean(route.request().headers().authorization?.endsWith('.signature'))
      if (searchParams.has('id')) {
        return ownsRequest && saved ? route.fulfill({ json: saved }) : route.fulfill({ status: 406, json: { message: 'Request not found' } })
      }
      return route.fulfill({ json: ownsRequest && saved ? [saved] : [] })
    }
    if (path.endsWith('/rpc/search_catalog')) {
      const { p_category, p_slug, p_fabric } = route.request().postDataJSON()
      const matches = (!p_category || p_category === 'blouses') && (!p_slug || p_slug === product.slug)
        && (!p_fabric || p_fabric === product.fabric)
      const items = matches ? [product] : []
      return route.fulfill({ json: { items, total: items.length, page: 1, pageSize: 24 } })
    }
    if (path.endsWith('/fabrics')) return route.fulfill({ json: [{ id: 'fabric-1', name: 'Soft Silk', slug: 'silk' }] })
    return route.fulfill({ json: [] })
  })
})

test('a saved Silk filter URL opens the Soft Silk results', async ({ page }) => {
  await page.goto('/fabric?fabric=Silk')
  await expect(page.getByRole('radio', { name: 'Soft Silk', exact: true })).toBeChecked()
  await expect(page.getByText(product.name, { exact: true })).toBeVisible()
})

test('an existing product pre-fills the studio and keeps catalogue shopping available', async ({ page }, testInfo) => {
  await page.goto(`/products/${product.slug}`)
  await expect(page.getByText('Fabric: Soft Silk', { exact: false })).toBeVisible()
  await expect(page.getByRole('button', { name: 'Add to bag', exact: true }).first()).toBeEnabled()
  await expect(page.getByRole('button', { name: 'Buy now' })).toBeEnabled()
  await page.getByRole('link', { name: 'Customise This Product' }).click()
  await expect(page).toHaveURL(/\/custom-studio\/customise\?product=studio-test-blouse&variant=variant-m/)
  await expect(page.getByRole('combobox', { name: 'Category', exact: true })).toHaveValue('blouses')
  await expect(page.getByLabel('Subcategory', { exact: true })).toHaveValue('Occasion blouse')
  await expect(page.getByLabel('Product name', { exact: true })).toHaveValue(product.name)
  const original = page.getByRole('region', { name: 'Original product for comparison' })
  await expect(original.getByRole('img', { name: product.name })).toBeVisible()
  await expect(original).toContainText('₹2,900')
  await page.screenshot({ path: testInfo.outputPath('studio-comparison.png'), fullPage: true })
  await page.getByRole('button', { name: 'Continue' }).click()
  await page.getByLabel('Fit', { exact: true }).selectOption('Relaxed')
  await page.getByLabel('Fabric', { exact: true }).selectOption({ label: 'Soft Silk' })
  await page.getByRole('button', { name: 'Continue' }).click()
  await page.getByText('Measurement guide').click()
  await expect(page.getByText(/Use a soft tape/)).toBeVisible()
  await page.getByLabel('Sizing method').selectOption('Custom size')
  await page.getByLabel('Chest / bust (cm)').fill('91.44')
  await page.getByLabel('Measurement unit').selectOption('in')
  await expect(page.getByLabel('Chest / bust (in)')).toHaveValue('36')
  await page.getByRole('button', { name: 'Back', exact: true }).click()
  await expect(page.getByLabel('Fit', { exact: true })).toHaveValue('Relaxed')
  await expect(page.getByLabel('Fabric', { exact: true })).toHaveValue('Silk')
})

test('a guest signs in and submits a validated request with multiple private attachments', async ({ page }, testInfo) => {
  await page.goto(`${studio}/create-design?category=jewellery`)
  await expect(page.getByText('Step 1 of 5')).toBeVisible()
  const next = page.getByRole('button', { name: 'Continue' })
  await next.click()
  await expect(page.getByRole('alert').getByText('Enter a name for your piece.')).toBeVisible()
  await page.getByLabel('Product name').fill('Wedding earrings')
  await page.getByLabel('Quantity').fill('2')
  await next.click()
  await page.getByRole('button', { name: 'Colour: Burgundy' }).click()
  await page.getByLabel('Material').fill('Sterling silver')
  await expect(page.getByLabel('Engraving date')).toHaveCount(0)
  await page.getByLabel('Add engraving').check()
  await expect(page.getByLabel('Engraving date')).toBeVisible()
  await page.getByLabel('Add engraving').uncheck()
  await next.click()
  const picker = page.getByLabel('Choose files')
  const dataTransfer = await page.evaluateHandle(() => {
    const data = new DataTransfer()
    data.items.add(new File(['bad'], 'draft.constructor'))
    data.items.add(new File(['%PDF-1.7'], 'sketch.pdf', { type: 'application/pdf' }))
    return data
  })
  await page.locator('.studio-drop').dispatchEvent('drop', { dataTransfer })
  await expect(page.getByRole('alert').getByText('draft.constructor isn’t a supported file type.')).toBeVisible()
  await expect(page.getByText('sketch.pdf')).toBeVisible()
  await picker.setInputFiles(['public/images/product-5.jpg', 'public/images/product-6.jpg'])
  await page.getByRole('button', { name: 'Remove product-6.jpg' }).click()
  await page.getByLabel('Reference descriptions').fill('Use the first picture for shape.')
  await next.click()
  await next.click()
  await expect(page.getByRole('alert').getByText('Enter a valid 6-digit delivery PIN code.')).toBeVisible()
  await expect(page.getByLabel('Quantity')).toHaveValue('2')
  await page.getByLabel('Minimum budget').fill('1000.50')
  await page.getByLabel('Maximum budget').fill('900')
  await next.click()
  await expect(page.getByRole('alert').getByText('The maximum budget must be at least the minimum.')).toBeVisible()
  await page.getByLabel('Maximum budget').fill('2000')
  await page.getByLabel('Delivery PIN code').fill('560001')
  await page.getByLabel('Customer name').fill('Studio Test')
  await page.locator('#studio-email').fill('studio@example.com')
  await page.getByLabel('Phone number').fill('9876543210')
  await next.click()
  await expect(page.getByRole('heading', { name: 'Review', exact: true })).toBeVisible()
  await expect(page.getByText('product-5.jpg')).toBeVisible()
  const preview = page.locator('.studio-attachment__preview img')
  await expect.poll(() => preview.evaluate((image: HTMLImageElement) =>
    image.naturalWidth > 0 && image.clientHeight === image.parentElement?.clientHeight,
  )).toBe(true)
  await expect(page.getByText('₹1,000.50')).toBeVisible()
  await expect(page.getByText('product-6.jpg')).toHaveCount(0)
  await page.getByRole('button', { name: 'Edit design preferences' }).click()
  await expect(page.getByLabel('Material')).toHaveValue('Sterling silver')
  await page.getByRole('button', { name: 'Save and return to review' }).click()
  const submit = page.getByRole('button', { name: 'Submit Customisation Request' })
  const writes: string[] = []
  page.on('request', (request) => {
    if (/customisation_save_draft|customisation_submit|storage\/v1\/object\/customisation-references/.test(request.url())) writes.push(request.url())
  })
  await submit.click()
  await expect(page.getByRole('heading', { name: 'Sign in to save or submit your request' })).toBeVisible()
  expect(writes).toEqual([])
  const draft = await page.evaluate(() => Object.entries(sessionStorage).find(([key]) => key.startsWith('factory1800:custom-studio:'))?.[1])
  expect(draft).toContain('#760f2b')
  expect(draft).not.toMatch(/studio@example\.com|9876543210|560001|product-5\.jpg|Studio Test/)
  await page.locator('#studio-sign-in').getByLabel('Email address').fill(customer.email)
  await page.locator('#studio-sign-in').getByLabel('Password').fill('test-password')
  await page.locator('#studio-sign-in').getByRole('button', { name: 'Sign in', exact: true }).click()
  await expect(page.getByRole('button', { name: 'Save draft', exact: true })).toBeVisible()
  await submit.click()
  await expect(page.getByRole('alert').getByText('Accept the terms to continue.')).toBeVisible()
  await page.getByRole('checkbox', { name: 'I agree to the terms and conditions.' }).check()
  await submit.click()
  await expect(page.getByRole('heading', { name: 'Customisation request received' })).toBeVisible()
  await expect(page.getByText('F18-CUS-000001')).toBeVisible()
  expect(writes.filter((url) => url.includes('/storage/v1/object/'))).toHaveLength(2)
  expect(writes.filter((url) => url.endsWith('/customisation_submit'))).toHaveLength(1)
  await page.screenshot({ path: testInfo.outputPath('studio-confirmation.png'), fullPage: true })
  await page.getByRole('link', { name: 'My Custom Orders' }).click()
  await expect(page.getByText('Wedding earrings')).toBeVisible()
  await page.getByRole('link', { name: 'View details' }).click()
  await expect(page.getByRole('heading', { name: 'Wedding earrings' })).toBeVisible()
  await expect(page.getByRole('button', { name: 'sketch.pdf' })).toBeVisible()
  await page.goto(`${studio}/confirmation`)
  await expect(page.getByRole('heading', { name: 'No confirmed submission to show' })).toBeVisible()
})

test('a customer can reopen a saved draft and cancel it from the account', async ({ page }) => {
  await page.addInitScript(({ key, data }) => localStorage.setItem(key, JSON.stringify(data)), {
    key: `sb-${process.env.E2E_SUPABASE_REF ?? 'xfrrpvwaenbagwdguxbn'}-auth-token`, data: session,
  })
  await page.goto(`${studio}/create-design?category=jewellery`)
  await page.getByLabel('Product name').fill('Saved studio draft')
  await page.getByRole('button', { name: 'Save draft' }).click()
  await expect(page.getByRole('heading', { name: 'Saved studio draft' })).toBeVisible()
  await page.getByRole('link', { name: 'Edit draft' }).click()
  await expect(page.getByLabel('Product name')).toHaveValue('Saved studio draft')
  await page.getByLabel('Product name').fill('Updated studio draft')
  await page.getByRole('button', { name: 'Save draft' }).click()
  await expect(page.getByRole('heading', { name: 'Updated studio draft' })).toBeVisible()
  await page.getByRole('button', { name: 'Cancel request' }).click()
  await page.getByRole('button', { name: 'Confirm cancellation' }).click()
  await expect(page.getByText('Draft · Cancelled')).toBeVisible()
  await expect(page.getByRole('link', { name: 'Edit draft' })).toHaveCount(0)
})

for (const width of [320, 768, 1440]) {
  test(`studio landing and request form fit a ${width}px viewport`, async ({ page }, testInfo) => {
    await page.setViewportSize({ width, height: 900 })
    await page.goto(studio)
    await expect(page.getByRole('heading', { name: 'Designed by You. Crafted for You.' })).toBeVisible()
    await expect(page.locator('.studio-categories li')).toHaveCount(configuration.categories.length)
    const navigation = width <= 760 ? 'Mobile navigation' : 'Primary navigation'
    await expect(page.getByRole('navigation', { name: navigation }).getByRole('link', { name: 'Custom Studio' })).toBeVisible()
    if (width === 768) {
      const navRows = await page.getByRole('navigation', { name: navigation }).getByRole('link').evaluateAll(
        (links) => [...new Set(links.map((link) => link.getBoundingClientRect().top))].length,
      )
      expect(navRows).toBe(1)
    }
    await expect(page.locator('footer').getByRole('link', { name: 'Custom Studio' })).toBeVisible()
    await expect.poll(() => page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(width)
    await page.screenshot({ path: testInfo.outputPath('studio-landing.png'), fullPage: true })
    await page.getByRole('link', { name: 'Start Customising' }).click()
    await expect(page.getByLabel('Customisation type')).toBeVisible()
    await expect.poll(() => page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(width)
    await page.screenshot({ path: testInfo.outputPath('studio-request.png'), fullPage: true })
    await page.addScriptTag({ content: axe.source })
    const violations = await page.evaluate(async () => {
      const result = await (window as typeof window & { axe: typeof axe }).axe.run('.studio-wizard', { resultTypes: ['violations'] })
      return result.violations.filter(({ impact }) => impact === 'serious' || impact === 'critical').map(({ id }) => id)
    })
    expect(violations).toEqual([])
  })
}

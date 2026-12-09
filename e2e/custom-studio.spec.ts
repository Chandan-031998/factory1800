import { expect, test } from '@playwright/test'
import axe from 'axe-core'

const studio = '/custom-studio'
const product = {
  id: 'studio-blouse-id', externalId: 'BLOUSE-TEST', slug: 'studio-test-blouse', name: 'Studio test blouse',
  category: 'Blouses', subcategory: 'Occasion blouse', fabric: 'Silk', occasion: 'Wedding',
  colour: 'Burgundy', description: 'A silk blouse.', care: '', price: 250000, originalPrice: null,
  images: [{ path: '/images/product-3.jpg', alt: 'Silk blouse' }], collection: 'Occasion',
  variants: [{ id: 'variant-m', sku: 'BLOUSE-TEST-M', title: null, price: 290000, originalPrice: null, size: 'M', colour: 'Burgundy', colourHex: '#760f2b', available: true }],
  matchingIds: [], isNew: false, isBestseller: false,
}
const navigation = [
  ['Home','/'], ['Sarees','/sarees'], ['Blouses','/blouses'], ['Jewellery','/jewellery'], ['Accessories','/accessories'],
  ['Saree Essentials','/saree-essentials'], ['Complete the Look','/complete-the-look'], ['Shop by Occasion','/occasion'],
].map(([label, url]) => ({ label, url, parent_id: null }))

test.beforeEach(async ({ page }) => {
  await page.route('**/rest/v1/**', async (route) => {
    const path = new URL(route.request().url()).pathname
    if (path.endsWith('/navigation_menus')) return route.fulfill({ json: navigation })
    if (path.endsWith('/rpc/search_catalog')) {
      const { p_category, p_slug } = route.request().postDataJSON()
      const items = (!p_category || p_category === 'blouses') && (!p_slug || p_slug === product.slug) ? [product] : []
      return route.fulfill({ json: { items, total: items.length, page: 1, pageSize: 24 } })
    }
    return route.fulfill({ json: [] })
  })
})

test('an existing product pre-fills the studio and keeps catalogue shopping available', async ({ page }, testInfo) => {
  await page.goto(`/products/${product.slug}`)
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
  await page.getByRole('button', { name: 'Continue' }).click()
  await page.getByText('Measurement guide').click()
  await expect(page.getByText(/Use a soft tape/)).toBeVisible()
  await page.getByLabel('Sizing method').selectOption('Custom size')
  await page.getByLabel('Chest / bust (cm)').fill('91.44')
  await page.getByLabel('Measurement unit').selectOption('in')
  await expect(page.getByLabel('Chest / bust (in)')).toHaveValue('36')
  await page.getByRole('button', { name: 'Back', exact: true }).click()
  await expect(page.getByLabel('Fit', { exact: true })).toHaveValue('Relaxed')
})

test('an original design validates inputs, reviews files and reports Phase 2 status', async ({ page }, testInfo) => {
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
  await submit.click()
  await expect(page.getByRole('alert').getByText('Accept the terms to continue.')).toBeVisible()
  await page.getByRole('checkbox', { name: 'I agree to the terms and conditions.' }).check()
  const writes: string[] = []
  page.on('request', (request) => {
    if (['POST', 'PUT', 'PATCH', 'DELETE'].includes(request.method())) writes.push(request.url())
  })
  await submit.click()
  await expect(page.getByRole('status').getByText(/Your request has not been sent/)).toBeVisible()
  await page.evaluate(() => window.scrollTo({ top: 0, behavior: 'instant' }))
  await page.screenshot({
    path: testInfo.outputPath('studio-review.png'), fullPage: true,
    style: '.search-overlay[aria-hidden="true"], .skip-link:not(:focus) { visibility: hidden; }',
  })
  expect(writes).toEqual([])
  const draft = await page.evaluate(() => Object.entries(sessionStorage).find(([key]) => key.startsWith('factory1800:custom-studio:'))?.[1])
  expect(draft).toContain('#760f2b')
  expect(draft).not.toMatch(/studio@example\.com|9876543210|560001|product-5\.jpg|Studio Test/)
  await page.reload()
  await expect(page.getByRole('combobox', { name: 'Category', exact: true })).toHaveValue('jewellery')
  await expect(page.getByLabel('Quantity')).toHaveValue('2')
  await page.goto(`${studio}/confirmation`)
  await expect(page.getByRole('heading', { name: 'Online submission opens in Phase 2' })).toBeVisible()
})

for (const width of [320, 768, 1440]) {
  test(`studio landing and request form fit a ${width}px viewport`, async ({ page }, testInfo) => {
    await page.setViewportSize({ width, height: 900 })
    await page.goto(studio)
    await expect(page.getByRole('heading', { name: 'Designed by You. Crafted for You.' })).toBeVisible()
    await expect(page.locator('.studio-categories li')).toHaveCount(14)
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

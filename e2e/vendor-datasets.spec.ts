import { test, expect, type Page, type Route, type Download } from '@playwright/test'
import { unzipSync, strFromU8 } from 'fflate'
import { readFile } from 'node:fs/promises'

const ref = process.env.E2E_SUPABASE_REF ?? 'xfrrpvwaenbagwdguxbn'
const product = '00000000-0000-4000-8000-000000000101'
const missing = '00000000-0000-4000-8000-000000000102'
const vendor = '00000000-0000-4000-8000-000000000103'
const first = '00000000-0000-4000-8000-000000000104'
const second = '00000000-0000-4000-8000-000000000105'
const user = { id: '00000000-0000-4000-8000-000000000106', aud: 'authenticated', email: 'fixture@example.test', app_metadata: {}, user_metadata: {} }
const original = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGOYoODwHwAEJAHwNZWBhgAAAABJRU5ErkJggg==', 'base64')
const originals = new Map([
  ['fixture/front.png', original],
  ['fixture/back.png', Buffer.concat([original, Buffer.from('original-back')])],
])
const paths = new Map([[first, 'fixture/front.png'], [second, 'fixture/back.png']])
const updatedAt = '2026-12-17T08:00:00+00:00'
const readyRows = [{
  id: product, vendor_id: vendor, store_name: 'Fixture Ateliers', name: 'Linen Jacket', sku: 'LJ-01',
  category_name: 'Fashion', subcategory_name: 'Jackets', available_quantity: 8, vendor_price: 450, updated_at: updatedAt,
  submitted_at: updatedAt, approval_status: 'submitted', variants: { total: 2, in_stock: 1, available_units: 8 },
  media: { thumbnail_id: first, available_images: 2, image_count: 2, linked_count: 2, available_count: 2, state: 'available' },
}, {
  id: missing, vendor_id: vendor, store_name: 'Fixture Ateliers', name: 'Unlinked Shirt', sku: 'US-01',
  category_name: 'Fashion', subcategory_name: 'Shirts', available_quantity: 0, vendor_price: 350, updated_at: updatedAt,
  submitted_at: null, approval_status: 'draft', variants: { total: 0, in_stock: 0, available_units: 0 },
  media: { thumbnail_id: null, available_images: 0, image_count: 0, linked_count: 0, available_count: 0, state: 'legacy_unlinked' },
}]

async function bytes(download: Download) {
  const path = await download.path()
  if (!path) throw new Error('Download not found')
  return readFile(path)
}

function respond(route: Route, value: unknown, status = 200) {
  return route.fulfill({ status, contentType: 'application/json', headers: { 'Content-Range': '*/0' }, body: JSON.stringify(value) })
}

async function mockDatasets(page: Page, options: { expirePreview?: boolean; denyOriginal?: boolean; admin?: boolean; phase2?: boolean; missingSources?: boolean } = {}) {
  const expires_at = Math.floor(Date.now() / 1000) + 3600
  const token = (value: object) => Buffer.from(JSON.stringify(value)).toString('base64url')
  const session = {
    access_token: `${token({ alg: 'none' })}.${token({ sub: user.id, aal: 'aal2', role: 'authenticated', exp: expires_at })}.fixture`,
    refresh_token: 'fixture', expires_at, user,
  }
  await page.addInitScript(({ key, session }) => localStorage.setItem(key, JSON.stringify(session)), { key: `sb-${ref}-auth-token`, session })
  const requests: { rpc: string; args: Record<string, unknown> }[] = []
  const requestedMedia: string[] = []
  let status = options.phase2 ? 'approved' : 'submitted'
  const linkedSources: unknown[] = []
  let expired = false
  let revisionTime = updatedAt
  const history: unknown[] = []
  await page.route('https://*.supabase.co/**', async route => {
    const url = new URL(route.request().url())
    const rpc = url.pathname.split('/').at(-1) ?? ''
    if (url.pathname.endsWith('/auth/v1/user')) return respond(route, user)
    if (rpc === 'get_my_roles') return respond(route, options.admin === false ? [] : ['admin'])
    if (rpc === 'admin_vendor_queue_count') return respond(route, 0)
    if (rpc === 'admin_vendor_list') return respond(route, { count: 0, rows: [], business_types: [] })
    if (rpc === 'admin_vendor_operational_list' || rpc === 'catalog_settlement_list') return respond(route, { count: 0, rows: [] })
    if (rpc === 'commercial_quote_list') return respond(route, { count: 0, rows: [], counts: {} })
    if (rpc === 'customisation_admin_requests') return respond(route, { total: 0, rows: [] })
    if (rpc === 'vendor-dataset-original') {
      const {media_id} = route.request().postDataJSON()
      const path = paths.get(media_id)
      if (!path) return respond(route,{error:'Original unavailable'},404)
      requestedMedia.push(media_id)
      const attempts = requestedMedia.filter(id=>id===media_id).length
      if (media_id===first && ((options.expirePreview && !expired && attempts===2) || (options.denyOriginal && attempts>=3))) {
        expired = true
        return respond(route,{error:'Original unavailable'},404)
      }
      return route.fulfill({status:200,contentType:'application/octet-stream',
        headers:{'x-media-type':'image/png','access-control-expose-headers':'x-media-type'},body:originals.get(path)})
    }
    if (rpc === 'admin_catalogue_sources') {
      if (options.missingSources) return respond(route, { code: 'PGRST202', message: 'Function not found' }, 404)
      return respond(route, linkedSources)
    }
    if (rpc === 'admin_catalogue_source_options') return respond(route, {
      event_id: '42', approved_at: updatedAt, media: [{ id: first, filename: 'front.png', available: true }],
    })
    if (rpc === 'admin_link_catalogue_source') {
      const args = route.request().postDataJSON()
      requests.push({ rpc, args })
      linkedSources.push({
        id: second, product_id: missing, product_name: 'Curated Linen Jacket', submission_id: product, submission_name: 'Linen Jacket',
        dataset_event_id: '42', vendor_name: 'Fixture Ateliers', media_ids: [first], linked_at: updatedAt,
        approved_at: updatedAt, ended_at: null, revision_reason: null, current_assignment: null,
      })
      return respond(route, second)
    }
    if (options.phase2 && rpc === 'products') return respond(route, [{ id: missing, name: 'Curated Linen Jacket', status: 'draft' }])
    if (!rpc.startsWith('admin_vendor_dataset') && rpc !== 'admin_review_vendor_dataset') return respond(route, [])
    const args = route.request().postDataJSON() as Record<string, unknown>
    requests.push({ rpc, args })
    if (rpc === 'admin_vendor_dataset_list') {
      const rows = (args.images === 'missing' ? readyRows.slice(1) : readyRows).map(row => row.id === product
        ? { ...row, approval_status: status, updated_at: revisionTime } : row)
      return respond(route, { rows, count: rows.length, vendors: [{ id: vendor, name: 'Fixture Ateliers' }], categories: [] })
    }
    if (rpc === 'admin_vendor_dataset_detail') {
      const row = args.target === missing ? readyRows[1] : readyRows[0]
      return respond(route, {
        product: { ...row, updated_at: revisionTime, category_name: row.subcategory_name, approval_status: row.id === product ? status : 'draft',
          description: 'Pure linen with a two-button closure', short_description: 'Linen jacket' },
        parent_category: 'Fashion', attributes: [{ key: 'material', label: 'Material', value: 'Linen', unit: null }],
        variants: [{ id: 'variant-1', sku: 'LJ-01-L', attribute_values: { size: 'L', color: 'Black' }, available_quantity: 8, vendor_price: 450, is_active: true }],
        media_count: row.media.linked_count, stock_history: [], history, media_state: row.media.state,
      })
    }
    if (rpc === 'admin_vendor_dataset_gallery') return respond(route, args.target === missing ? [] :
      [...paths].map(([id, path]) => ({
        id, label: 'Linen jacket', type: 'image/png', filename: path.split('/').at(-1), available: true,
        primary: id === first, size: String(originals.get(path)?.length), width: '400', height: '600', unavailable_reason: null,
      })))
    if (rpc === 'admin_review_vendor_dataset') {
      const previous = status
      status = { start: 'under_review', approve: 'approved', corrections: 'draft' }[String(args.operation)] ?? 'rejected'
      revisionTime = '2026-12-17T08:01:00+00:00'
      history.unshift({
        id: history.length + 1, actor_id: user.id, event: args.operation, from_status: previous, to_status: status,
        note: args.note, correction_topics: args.correction_topics, occurred_at: revisionTime,
      })
      return respond(route, null)
    }
    return respond(route, [])
  })
  return { requestedMedia, requests }
}

test('admin sidebar keeps its position and disclosures through route changes and browser history', async ({ page }) => {
  await page.emulateMedia({ reducedMotion: 'reduce' })
  await mockDatasets(page)
  await page.goto('/admin/vendors/products')
  const nav = page.getByRole('navigation', { name: 'Admin navigation' })
  const vendor = nav.getByRole('button', { name: 'Vendor Management' })
  const studio = nav.getByRole('button', { name: 'Custom Studio' })
  const sidebar = await nav.elementHandle()
  const scrollTop = () => nav.evaluate(node => node.scrollTop)

  for (const [path, label, heading] of [
    ['assignments', 'Assigned Products', 'Products'],
    ['inventory', 'Vendor Inventory', 'Vendor Inventory'],
    ['orders', 'Vendor Orders', 'Vendor Orders'],
    ['custom-requests', 'Custom Requests', 'Custom Requests'],
    ['quotations', 'Quotations', 'Commercial quotations'],
    ['settlements', 'Payments & Settlements', 'Payments & Settlements'],
    ['products', 'Vendor Products', 'Vendor Products'],
  ]) {
    const link = nav.getByRole('link', { name: label, exact: true })
    await link.scrollIntoViewIfNeeded()
    const offset = await scrollTop()
    expect(offset).toBeGreaterThan(0)
    await link.click()
    await expect(page).toHaveURL(`/admin/vendors/${path}`)
    await expect(page.getByRole('heading', { name: heading, exact: true })).toBeVisible()
    await expect(link).toHaveAttribute('aria-current', 'page')
    await expect(vendor).toHaveAttribute('aria-expanded', 'true')
    expect(await scrollTop()).toBe(offset)
    expect(await sidebar.evaluate(node => node.isConnected)).toBe(true)
  }

  await nav.evaluate(node => { node.scrollTop += 120 })
  const historyOffset = await scrollTop()
  await page.goBack()
  await expect(nav.getByRole('link', { name: 'Payments & Settlements', exact: true })).toHaveAttribute('aria-current', 'page')
  expect(await scrollTop()).toBe(historyOffset)
  await page.goForward()
  await expect(nav.getByRole('link', { name: 'Vendor Products', exact: true })).toHaveAttribute('aria-current', 'page')
  expect(await scrollTop()).toBe(historyOffset)

  await expect(studio).toHaveAttribute('aria-expanded', 'false')
  await vendor.click()
  const vendorContent = page.locator(`[id="${await vendor.getAttribute('aria-controls')}"]`)
  await expect(vendorContent).toHaveCSS('grid-template-rows', '0px')
  const salesLink = nav.getByRole('link', { name: 'Custom Product Requests', exact: true })
  await salesLink.scrollIntoViewIfNeeded()
  const studioOffset = await scrollTop()
  await salesLink.click()
  const studioLink = nav.getByRole('link', { name: 'Customisation Requests', exact: true })
  await expect(page).toHaveURL('/admin/custom-studio/requests')
  await expect(studio).toHaveAttribute('aria-expanded', 'true')
  await expect(studioLink).toHaveAttribute('aria-current', 'page')
  await expect(vendor).toHaveAttribute('aria-expanded', 'false')
  expect(await scrollTop()).toBe(studioOffset)
  await page.goBack()
  await expect(page).toHaveURL('/admin/vendors/products')
  await expect(vendor).toHaveAttribute('aria-expanded', 'true')
  await expect(studio).toHaveAttribute('aria-expanded', 'true')
  expect(await scrollTop()).toBe(studioOffset)
})

test('mobile admin drawer retains its scroll independently of the workspace', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 620 })
  await mockDatasets(page)
  await page.goto('/admin/vendors/products')
  await expect(page.getByRole('img', { name: 'Linen Jacket original' })).toBeVisible()
  const nav = page.getByRole('navigation', { name: 'Admin navigation' })
  const main = page.getByRole('main')
  const open = page.getByRole('button', { name: 'Open navigation' })
  await main.evaluate(node => { node.scrollTop = 100 })
  const mainOffset = await main.evaluate(node => node.scrollTop)
  expect(mainOffset).toBeGreaterThan(0)
  await open.click()
  const inventory = nav.getByRole('link', { name: 'Vendor Inventory', exact: true })
  await inventory.scrollIntoViewIfNeeded()
  const offset = await nav.evaluate(node => node.scrollTop)
  expect(offset).toBeGreaterThan(0)
  expect(await main.evaluate(node => node.scrollTop)).toBe(mainOffset)
  await inventory.click()
  await expect(page.getByRole('heading', { name: 'Vendor Inventory', exact: true })).toBeVisible()
  await expect(page.locator('.admin-sidebar')).not.toHaveClass(/is-open/)
  expect(await main.evaluate(node => node.scrollTop)).toBe(0)
  await open.click()
  await expect(inventory).toHaveAttribute('aria-current', 'page')
  expect(await nav.evaluate(node => node.scrollTop)).toBe(offset)
  await page.goBack()
  await expect(page.getByRole('heading', { name: 'Vendor Products', exact: true })).toBeVisible()
  await open.click()
  await expect(nav.getByRole('link', { name: 'Vendor Products', exact: true })).toHaveAttribute('aria-current', 'page')
  expect(await nav.evaluate(node => node.scrollTop)).toBe(offset)
})

for (const route of ['products', 'inventory']) {
  test(`${route} shows an authorized thumbnail, distinguishes missing media and filters stock datasets`, async ({ page }) => {
    const { requestedMedia, requests } = await mockDatasets(page)
    await page.goto(`/admin/vendors/${route}`)
    await expect(page.getByRole('img', { name: 'Linen Jacket original' })).toBeVisible()
    await expect(page.getByText('Legacy image has no linked original')).toBeVisible()
    await expect(page.getByText('Fashion / Jackets')).toBeVisible()
    await expect(page.getByText('1/2 variants in stock', { exact: false })).toBeVisible()
    expect(requestedMedia).toEqual([first])
    await page.getByLabel('Original images').selectOption('missing')
    await expect(page.getByText('Linen Jacket')).toHaveCount(0)
    expect(requests.at(-1)?.args).toMatchObject({ images: 'missing' })
    await page.setViewportSize({ width: 390, height: 844 })
    await expect(page.getByRole('link', { name: route === 'products' ? 'View dataset' : 'View details' })).toBeVisible()
  })
}

test('gallery retries an unavailable preview and downloads unmodified originals and a ZIP', async ({ page }) => {
  await mockDatasets(page, { expirePreview: true })
  await page.goto(`/admin/vendors/products/${product}`)
  await expect(page.getByRole('button', { name: 'Preview front.png' })).toBeVisible()
  await expect(page.getByRole('button', { name: 'Preview back.png' })).toBeVisible()
  await expect(page.getByText('400 × 600 px', { exact: false }).first()).toBeVisible()
  await page.getByRole('button', { name: 'Preview front.png' }).scrollIntoViewIfNeeded()
  await expect(page.getByRole('img', { name: 'Linen jacket', exact: true }).first()).toBeVisible()
  await page.getByRole('button', { name: 'Preview front.png' }).click()
  const modal = page.getByRole('dialog', { name: 'front.png' })
  await expect(modal.getByText('Preview failed', { exact: false })).toBeVisible()
  await modal.getByRole('button', { name: 'Refresh preview' }).click()
  await expect(modal.getByRole('img', { name: 'front.png' })).toBeVisible()
  const originalDownload = page.waitForEvent('download')
  await modal.getByRole('button', { name: 'Download original', exact: true }).click()
  expect(await bytes(await originalDownload)).toEqual(original)
  await modal.getByRole('button', { name: 'Close' }).click()

  const archiveDownload = page.waitForEvent('download')
  await page.getByRole('button', { name: 'Download all authorized media (ZIP)' }).click()
  const archive = unzipSync(await bytes(await archiveDownload))
  expect(Buffer.from(archive['originals/1-front.png'])).toEqual(originals.get('fixture/front.png'))
  expect(Buffer.from(archive['originals/2-back.png'])).toEqual(originals.get('fixture/back.png'))
  expect(JSON.parse(strFromU8(archive['dataset.json']))).toMatchObject({
    product: { sku: 'LJ-01' }, mediaFiles: [{ id: first, entry: 'originals/1-front.png' }, { id: second, entry: 'originals/2-back.png' }],
  })
})

test('denied original is reported without creating a substituted download', async ({ page }) => {
  await mockDatasets(page, { denyOriginal: true })
  const downloads: Download[] = []
  page.on('download', download => downloads.push(download))
  await page.goto(`/admin/vendors/products/${product}`)
  const tile = page.getByRole('button', { name: 'Preview front.png' })
  await tile.scrollIntoViewIfNeeded()
  await expect(tile.getByRole('img')).toBeVisible()
  await tile.click()
  await expect(page.getByRole('dialog').getByRole('img')).toBeVisible()
  await page.getByRole('button', { name: 'Download original', exact: true }).click()
  await expect(page.getByRole('alert')).toContainText('The original file is unavailable')
  expect(downloads).toHaveLength(0)
})

test('starts review and approves a dataset with no retail price in the request', async ({ page }) => {
  const { requests } = await mockDatasets(page)
  await page.goto(`/admin/vendors/products/${product}`)
  await page.getByRole('button', { name: 'Start review' }).click()
  await page.getByRole('dialog').getByRole('button', { name: 'Start review' }).click()
  await page.getByRole('button', { name: 'Approve dataset' }).click()
  const modal = page.getByRole('dialog')
  await modal.getByLabel('Reason and instructions').fill('Originals and all specifications checked.')
  await modal.getByLabel('I reviewed the original media', { exact: false }).check()
  await modal.getByRole('button', { name: 'Approve dataset' }).click()
  await expect(page.getByRole('heading', { name: 'Review and resubmission history' })).toBeVisible()
  await expect(page.getByRole('cell', { name: 'Originals and all specifications checked.' })).toBeVisible()
  expect(requests.filter(request => request.rpc === 'admin_review_vendor_dataset').at(-1)?.args).toEqual({
    target: product, operation: 'approve', note: 'Originals and all specifications checked.',
    correction_topics: [], expected_updated_at: '2026-12-17T08:01:00+00:00',
  })
})

test('requests categorised corrections from inventory', async ({ page }) => {
  const { requests } = await mockDatasets(page)
  await page.goto('/admin/vendors/inventory')
  await page.getByRole('button', { name: 'Request corrections' }).click()
  const modal = page.getByRole('dialog')
  await modal.getByLabel('Additional images').check()
  await modal.getByLabel('Variant corrections').check()
  await modal.getByLabel('Reason and instructions').fill('Add a rear photo and confirm sizes.')
  await modal.getByRole('button', { name: 'Request corrections' }).click()
  await expect(modal).not.toBeVisible()
  expect(requests.find(request => request.rpc === 'admin_review_vendor_dataset')?.args).toMatchObject({
    operation: 'corrections', correction_topics: ['images', 'variants'], note: 'Add a rear photo and confirm sizes.',
  })
})

test('Vendor session cannot enter the Admin dataset gallery', async ({ page }) => {
  const { requests } = await mockDatasets(page, { admin: false })
  await page.goto(`/admin/vendors/products/${product}`)
  await expect(page).toHaveURL(/\/admin\/login(?:\?|$)/)
  expect(requests).toEqual([])
})

test('Admin links an approved version and selected original to an existing catalogue UUID', async ({ page }) => {
  const { requests } = await mockDatasets(page, { phase2: true })
  await page.goto(`/admin/vendors/products/${product}`)
  await page.getByRole('button', { name: 'Link existing catalogue product' }).click()
  const modal = page.getByRole('dialog', { name: 'Link approved catalogue source' })
  await modal.getByRole('combobox', { name: 'Catalogue product', exact: true }).selectOption(missing)
  await modal.getByLabel('front.png').check()
  await modal.getByRole('button', { name: 'Save source link' }).click()
  await expect(modal).not.toBeVisible()
  await expect(page.getByRole('link', { name: 'Curated Linen Jacket' })).toHaveAttribute('href', `/admin/products/${missing}/edit`)
  await expect(page.getByRole('link', { name: 'Manage supplier assignment' })).toHaveAttribute('href', `/admin/vendors/assignments?assign=${missing}`)
  expect(requests.find(request => request.rpc === 'admin_link_catalogue_source')?.args).toEqual({
    product: missing, submission: product, approved_event: '42', selected_media: [first], expected_source: null,
  })
})

test('manual creation opens the draft editor and leaves linking explicit', async ({ page }) => {
  const { requests } = await mockDatasets(page, { phase2: true })
  await page.goto(`/admin/vendors/products/${product}`)
  await page.getByRole('link', { name: 'Create catalogue product' }).click()
  await expect(page).toHaveURL(new RegExp(`/admin/products/new\\?dataset=${product}$`))
  await expect(page.getByRole('heading', { name: 'Add product' })).toBeVisible()
  await expect(page.getByRole('combobox', { name: 'Status', exact: true })).toHaveValue('draft')
  await expect(page.getByRole('link', { name: 'Open source dataset' })).toHaveAttribute('href', `/admin/vendors/products/${product}`)
  expect(requests.some(request => request.rpc === 'admin_link_catalogue_source')).toBe(false)
})

test('missing Phase 2 backend preserves Phase 1 dataset review and gallery', async ({ page }) => {
  await mockDatasets(page, { missingSources: true })
  await page.goto(`/admin/vendors/products/${product}`)
  await expect(page.getByRole('alert').filter({ hasText: 'Source linking requires the Phase 2 catalogue migration' })).toBeVisible()
  await expect(page.getByRole('button', { name: 'Start review' })).toBeVisible()
  await expect(page.getByRole('button', { name: 'Preview front.png' })).toBeVisible()
})

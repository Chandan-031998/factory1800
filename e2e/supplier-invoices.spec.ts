import { expect, test, type Page } from '@playwright/test'

const project = process.env.E2E_SUPABASE_REF ?? 'xfrrpvwaenbagwdguxbn'
const vendor = 'd5300000-0000-4000-8000-000000000001'
const fulfilment = 'd5300000-0000-4000-8000-000000000002'
const invoice = 'd5300000-0000-4000-8000-000000000003'
const original = 'd5300000-0000-4000-8000-000000000004'
const item = 'd5300000-0000-4000-8000-000000000005'
const admin = 'd5300000-0000-4000-8000-000000000006'
const user = { id: admin, aud: 'authenticated', app_metadata: {}, user_metadata: {}, email: 'admin@example.test' }
const base = '/admin/vendors/vendor-invoices'
const stamp = '2026-12-18T06:00:00Z'
const candidate = { item_id: item, order_id: fulfilment, order_number: 'SHIP-53', product_name: 'Linen shirt', variant_description: 'Large',
  quantity: 2, agreed_unit_paise: 10005, delivered_at: stamp }
const assigned = { ...candidate, reported_unit_paise: 10006, agreed_paise: 20010, reported_paise: 20012, currently_eligible: true,
  earning_id: null, settlement_id: null, settlement_status: null, eligible_earning_paise: 0, matched_paise: 0 }
const versionOne = { number: 1, submitted_at: stamp, author_side: 'admin', invoice_date: '2026-12-17', received_date: '2026-12-18',
  supplier_number: 'INV-53', supplier_business: 'Fixture Textiles', supplier_tax_id: null, currency: 'INR',
  document_id: original, document: { id: original, filename: 'supplier.pdf', available: true, size_bytes: 80 },
  subtotal_paise: 20012, tax_paise: 0, tax_mode: 'none', adjustment_paise: 0, adjustment_reason: '', total_paise: 20012,
  shared_notes: 'Shared shipment note', internal_note: 'Private reconciliation note', lines: [assigned] }

async function mockInvoices(page: Page, initial: 'empty' | 'under_review' | 'submitted' = 'empty') {
  const expiresAt = Math.floor(Date.now() / 1000) + 3600
  const encode = (value: object) => Buffer.from(JSON.stringify(value)).toString('base64url')
  const session = { access_token: `${encode({ alg: 'none' })}.${encode({ sub: admin, role: 'authenticated', aal: 'aal2', exp: expiresAt })}.fixture`,
    expires_at: expiresAt, refresh_token: 'fixture', user }
  await page.addInitScript(({ key, session }) => localStorage.setItem(key, JSON.stringify(session)),
    { key: `sb-${project}-auth-token`, session })
  const commands: Record<string, unknown>[] = []
  const signs: Record<string, unknown>[] = []
  const registers: Record<string, unknown>[] = []
  let state: string = initial === 'empty' ? 'draft' : initial
  let revision = initial === 'empty' ? 0 : 4
  let versions = initial === 'empty' ? [] : [versionOne, { ...versionOne, number: 2, supplier_number: 'INV-53-REVISED' }].reverse()
  const events: { id: number; version: number; state: string; action: string; occurred_at: string; actor_side: string; reason: string }[] = []
  await page.route('https://*.supabase.co/**', async route => {
    const url = new URL(route.request().url())
    const endpoint = url.pathname.split('/').at(-1)
    let result: unknown = []
    if (url.pathname.endsWith('/auth/v1/user')) result = user
    else if (endpoint === 'get_my_roles') result = ['admin']
    else if (endpoint === 'admin_vendor_queue_count') result = 0
    else if (endpoint === 'admin_vendor_list') result = { rows: [{ id: vendor, store_name: 'Fixture Textiles', business_name: 'Fixture Textiles' }], count: 1 }
    else if (endpoint === 'supplier_invoice_candidates') result = { rows: [candidate], count: 1 }
    else if (endpoint === 'supplier_invoice_list') result = { count: versions.length ? 1 : 0, rows: versions.length ? [{
      id: invoice, reference: 'SINV-53', vendor_id: vendor, vendor_name: 'Fixture Textiles', origin: 'admin', state,
      supplier_number: 'INV-53', total_paise: 20012, invoice_date: '2026-12-17', received_date: '2026-12-18',
    }] : [], summary: { recorded_paise: versions.length ? '20012' : '0', approved_paise: '0', awaiting: versions.length ? 1 : 0,
      corrections_requested: 0, rejected: 0 } }
    else if (endpoint === 'supplier_invoice_detail') result = {
      id: invoice, reference: 'SINV-53', vendor_id: vendor, vendor_name: 'Fixture Textiles', origin: 'admin', state, revision,
      version: versions[0]?.number ?? 0, approved_version: state === 'approved' ? versions[0].number : null, versions, events,
      allowed_actions: { draft: ['save', 'submit'], submitted: ['start'], under_review: ['corrections', 'approve', 'reject'],
        corrections_requested: ['save', 'submit'], approved: ['flag'] }[state] ?? [],
    }
    else if (endpoint === 'supplier_invoice_command') {
      const input = route.request().postDataJSON()
      commands.push(input)
      if (input.action !== 'create') revision += 1
      if (input.action === 'submit') {
        state = 'submitted'
        versions = [{ ...versionOne, ...input.body, document: versionOne.document, lines: [assigned] }]
      }
      if (input.action === 'start') state = 'under_review'
      if (input.action === 'approve') state = 'approved'
      if (input.action === 'corrections') state = 'corrections_requested'
      if (input.action !== 'create') events.unshift({ id: revision, version: versions[0]?.number ?? 0, state, action: input.action,
        occurred_at: stamp, actor_side: 'admin', reason: input.body.reason ?? '' })
      result = { id: invoice, reference: 'SINV-53', state, revision, version: versions[0]?.number ?? 0 }
    } else if (endpoint === 'supplier_invoice_register_original') {
      registers.push(route.request().postDataJSON())
      result = versionOne.document
    } else if (endpoint === 'supplier_invoice_original') {
      const input = route.request().postDataJSON()
      const filename = input.version_number === 1 ? 'supplier.pdf' : 'corrected.pdf'
      result = { bucket: 'supplier-invoice-originals', path: `${invoice}/${admin}/${filename}`, filename }
    } else if (url.pathname.includes('/object/sign/') && route.request().method() === 'POST') {
      signs.push(route.request().postDataJSON())
      result = { signedURL: `/object/sign/supplier-invoice-originals/${invoice}/${admin}/${endpoint}?token=fixture` }
    } else if (url.pathname.includes('/object/sign/')) {
      return route.fulfill({ contentType: 'application/pdf', body: '%PDF-1.4\n%%EOF',
        headers: url.searchParams.has('download') ? { 'Content-Disposition': `attachment; filename="${endpoint}"` } : {} })
    } else if (url.pathname.includes('/storage/v1/object/supplier-invoice-originals/')) {
      result = { Key: url.pathname, Id: original }
    } else if (endpoint === 'admin_vendor_operational_list') result = { count: 1, rows: [{ id: fulfilment, vendor_id: vendor,
      store_name: 'Fixture Textiles', order_number: 'SHIP-53', vendor_invoice_number: 'LEGACY-53',
      vendor_invoice_received_at: stamp, vendor_earnings: 200.1, currency: 'INR' }] }
    await route.fulfill({ contentType: 'application/json', body: JSON.stringify(result) })
  })
  return { commands, registers, signs }
}

test('Admin records a received supplier invoice with an immutable original and exact paise', async ({ page }) => {
  const { commands, registers } = await mockInvoices(page)
  await page.goto(base)
  await page.getByRole('link', { name: 'Record Invoice' }).click()
  await page.getByRole('combobox', { name: 'Approved vendor' }).selectOption(vendor)
  await page.getByRole('button', { name: 'Create received invoice draft' }).click()
  await page.getByLabel('Supplier invoice number').fill('INVOICE-A')
  await page.getByLabel('Invoice date', { exact: true }).fill('2026-12-17')
  await page.getByLabel('Invoice received date').fill('2026-12-18')
  await page.getByLabel('Original supplier-issued PDF').setInputFiles({ name: 'supplier.pdf', mimeType: 'application/pdf', buffer: Buffer.from('%PDF-1.4\n%%EOF') })
  await page.getByRole('button', { name: 'Upload original PDF' }).click()
  await expect(page.getByRole('status')).toContainText('Original PDF registered')
  await page.getByRole('button', { name: 'Add Linen shirt from SHIP-53' }).click()
  await page.getByRole('textbox', { name: 'Reported unit amount for Linen shirt from SHIP-53' }).fill('100.06')
  await page.getByLabel('Supplier-reported subtotal (INR)').fill('200.12')
  await page.getByLabel('Supplier-reported total (INR)').fill('200.11')
  await page.getByRole('button', { name: 'Record received invoice' }).click()
  await expect(page.getByRole('alert')).toContainText('reconcile')
  await page.getByLabel('Supplier-reported total (INR)').fill('200.12')
  await page.getByLabel('Internal Admin notes').fill('Private note')
  await page.getByRole('button', { name: 'Record received invoice' }).click()
  await expect(page.getByRole('heading', { name: 'Submitted version 1' })).toBeVisible()
  expect(registers[0]).toMatchObject({ target: invoice, filename: 'supplier.pdf', object_path: expect.stringMatching(new RegExp(`^${invoice}/${admin}/`)) })
  expect(commands).toMatchObject([{ action: 'create', supplier: vendor }, { action: 'submit', expected_revision: 0, body: {
    subtotal_paise: 20012, total_paise: 20012, document_id: original, internal_note: 'Private note',
    lines: [{ item_id: item, quantity: 2, reported_unit_paise: 10006 }],
  } }])
})

test('Admin reviews a discrepancy and can preview, download and print an older version', async ({ page }) => {
  const { commands, signs } = await mockInvoices(page, 'under_review')
  await page.setViewportSize({ width: 390, height: 844 })
  await page.goto(`${base}/${invoice}`)
  await page.getByRole('link', { name: 'View Invoice History' }).click()
  await page.getByRole('button', { name: 'Version 1' }).click()
  await page.getByRole('button', { name: 'Preview Original' }).click()
  const originalDialog = page.getByRole('dialog', { name: 'supplier.pdf' })
  await expect(originalDialog.locator('iframe')).toHaveAttribute('src', /\/object\/sign\/supplier-invoice-originals\//)
  await expect(originalDialog.locator('iframe')).toHaveAttribute('sandbox', '')
  await originalDialog.getByRole('button', { name: 'Close' }).click()
  const downloaded = page.waitForEvent('download')
  await page.getByRole('button', { name: 'Download Original' }).click()
  expect((await downloaded).suggestedFilename()).toBe('supplier.pdf')
  expect(signs).toEqual([{ expiresIn: 60 }, { expiresIn: 60 }])
  await page.getByRole('button', { name: 'Approve Invoice' }).click()
  const approval = page.getByRole('dialog', { name: 'Approve Invoice' })
  await expect(approval.getByRole('button', { name: 'Approve Invoice' })).toBeDisabled()
  await approval.getByLabel('Discrepancy explanation').fill('Reviewed supplier rounding from original')
  await approval.getByRole('button', { name: 'Approve Invoice' }).click()
  await expect(page.getByText('Approved version 2')).toBeVisible()
  await page.getByRole('link', { name: 'Printable received summary' }).click()
  await expect(page.getByRole('heading', { name: 'Received supplier invoice summary' })).toBeVisible()
  await expect(page.getByText('Private reconciliation note')).toHaveCount(0)
  expect(commands[0]).toMatchObject({ action: 'approve', expected_revision: 4, body: { reason: 'Reviewed supplier rounding from original' } })
})

test('Admin requests corrections and can still open the separate legacy order archive', async ({ page }) => {
  const { commands } = await mockInvoices(page, 'submitted')
  await page.goto(base)
  await page.getByRole('link', { name: 'View Invoice' }).click()
  await page.getByRole('button', { name: 'Review Invoice' }).click()
  await page.getByRole('dialog').getByRole('button', { name: 'Review Invoice' }).click()
  await page.getByRole('button', { name: 'Request Corrections' }).click()
  const dialog = page.getByRole('dialog', { name: 'Request Corrections' })
  await dialog.getByLabel('Reason').fill('Supply corrected original')
  await dialog.getByRole('button', { name: 'Request Corrections' }).click()
  await expect(page.getByText('Supply corrected original', { exact: true })).toBeVisible()
  expect(commands).toMatchObject([{ action: 'start' }, { action: 'corrections', body: { reason: 'Supply corrected original' } }])
  await page.getByRole('link', { name: 'Vendor Invoices', exact: true }).last().click()
  await page.getByRole('link', { name: 'Legacy invoice archive' }).click()
  await expect(page.getByRole('heading', { name: 'Legacy Supplier Invoice Archive' })).toBeVisible()
  await expect(page.getByRole('link', { name: 'View details' })).toHaveAttribute('href', `/admin/vendors/orders/${fulfilment}`)
})

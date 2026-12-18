import { test, expect, type Page } from '@playwright/test'

const project = process.env.E2E_SUPABASE_REF ?? 'xfrrpvwaenbagwdguxbn'
const vendor = 'd5100000-0000-4000-8000-000000000001'
const product = 'd5100000-0000-4000-8000-000000000002'
const quote = 'd5100000-0000-4000-8000-000000000003'
const version = 'd5100000-0000-4000-8000-000000000004'
const line = 'd5100000-0000-4000-8000-000000000005'
const user = { id: 'd5100000-0000-4000-8000-000000000006', aud: 'authenticated', app_metadata: {}, user_metadata: {}, email: 'admin@example.test' }
const base = '/admin/vendors/quotations'
const offer = {
  id: version, number: 1, author_party: 'vendor', base_version: null, subject: 'Linen supply offer',
  quote_date: '2026-12-18', valid_until: '2027-01-18', terms: 'Packaging included', shared_notes: 'Deliver folded',
  tax_terms: 'Tax terms agreed separately', vendor_business: 'Fixture Textiles Ltd', sent_at: '2026-12-18T06:00:00Z',
  internal_note: 'Private purchasing notes',
  lines: [{ id: line, catalogue_id: product, submission_id: null, variant_id: null, snapshot_name: 'Linen shirt', sku: 'LINEN-001',
    variant_name: null, unit_price_paise: 34567, reference_quantity: 2, preparation_days: 3, customization: false, notes: '', total_paise: 69134 }],
  total_paise: 69134,
}

async function fixture(page: Page, initial: 'incoming' | 'accepted' | 'empty') {
  const exp = Math.floor(Date.now() / 1000) + 3600
  const encode = (value: object) => Buffer.from(JSON.stringify(value)).toString('base64url')
  const session = { access_token: `${encode({ alg: 'none' })}.${encode({ sub: user.id, role: 'authenticated', aal: 'aal2', exp })}.fixture`,
    refresh_token: 'fixture', expires_at: exp, user }
  await page.addInitScript(({ key, session }) => localStorage.setItem(key, JSON.stringify(session)), { key: `sb-${project}-auth-token`, session })
  let state = initial === 'accepted' ? 'accepted' : initial === 'incoming' ? 'awaiting_admin_response' : 'draft'
  let revision = initial === 'empty' ? 0 : 1
  let current = offer
  const commands: Record<string, unknown>[] = []
  const applications: { line_id: string; assignment_id: string; product_id: string; applied_at: string }[] = []
  await page.route('https://*.supabase.co/**', async route => {
    const url = new URL(route.request().url())
    const endpoint = url.pathname.split('/').at(-1)
    let value: unknown = []
    if (url.pathname.endsWith('/auth/v1/user')) value = user
    else if (endpoint === 'get_my_roles') value = ['admin']
    else if (endpoint === 'admin_vendor_queue_count') value = 0
    else if (endpoint === 'admin_vendor_list') value = { rows: [{ id: vendor, store_name: 'Fixture Textiles' }], count: 1 }
    else if (endpoint === 'commercial_quote_products') value = [{ id: product, kind: 'catalogue', name: 'Linen shirt', sku: 'LINEN-001', suggested_paise: null, variants: [] }]
    else if (endpoint === 'commercial_quote_list') value = { count: initial === 'empty' ? 0 : 1,
      rows: initial === 'empty' ? [] : [{ id: quote, vendor_id: vendor, vendor_name: 'Fixture Textiles', reference: 'CSQ-11',
        state, initiator: 'vendor', latest_author: 'vendor', subject: offer.subject, quote_date: offer.quote_date }],
      counts: { all: initial === 'empty' ? 0 : 1, received: initial === 'empty' ? 0 : 1 } }
    else if (endpoint === 'commercial_quote_detail') value = {
      id: quote, vendor_id: vendor, vendor_name: 'Fixture Textiles', supplier_operational: true, offer_eligible: true, reference: 'CSQ-11', revision,
      state, initiator: initial === 'empty' ? 'admin' : 'vendor', latest_author: state === 'draft' ? null : current.author_party,
      latest_version: state === 'draft' ? null : version, accepted_version: state === 'accepted' ? version : null,
      response_party: state === 'awaiting_admin_response' ? 'admin' : state === 'awaiting_vendor_response' ? 'vendor' : null,
      versions: state === 'draft' ? [{ ...current, number: null, sent_at: null }] : [current], events: [], applications,
    }
    else if (endpoint === 'commercial_quote_review_context') value = { variant_specific: false, products: [{ id: product, name: 'Linen shirt', current_assignment: null }] }
    else if (endpoint === 'commercial_quote_command') {
      const input = route.request().postDataJSON()
      commands.push(input)
      revision += 1
      if (input.action === 'send') {
        state = 'awaiting_vendor_response'
        current = { ...offer, subject: input.body.subject, author_party: 'admin', internal_note: input.body.internal_note,
          valid_until: input.body.valid_until, quote_date: input.body.quote_date }
      }
      if (input.action === 'apply') applications.push({ line_id: line, assignment_id: version, product_id: product, applied_at: offer.sent_at })
      value = { id: quote, reference: 'CSQ-11', assignment_id: input.action === 'apply' ? version : null }
    }
    await route.fulfill({ contentType: 'application/json', body: JSON.stringify(value) })
  })
  return commands
}

test('Admin sends a commercial quote with exact paise and separate internal notes', async ({ page }) => {
  const commands = await fixture(page, 'empty')
  await page.goto(base)
  await page.getByRole('link', { name: 'Create quotation' }).click()
  await page.getByRole('combobox', { name: 'Approved vendor' }).selectOption(vendor)
  await page.getByLabel('Quotation subject').fill('Linen replenishment')
  await page.getByRole('combobox', { name: 'Product or approved dataset' }).selectOption(`catalogue:${product}`)
  await page.getByLabel('Unit supply price (INR)').fill('345.67')
  await page.getByLabel('Internal Admin notes').fill('Private maximum')
  await page.getByRole('button', { name: 'Preview', exact: true }).click()
  const preview = page.getByRole('dialog', { name: 'Quotation preview' })
  await expect(preview.getByText('Indicative quotation value ₹345.67')).toBeVisible()
  await expect(preview.getByText('Private maximum')).toHaveCount(0)
  await preview.getByRole('button', { name: 'Close preview' }).click()
  await page.getByRole('button', { name: 'Send quotation' }).click()
  await expect(page).toHaveURL(`${base}/${quote}`)
  expect(commands[0]).toMatchObject({ side: 'admin', action: 'send', target: null, supplier: vendor,
    body: { subject: 'Linen replenishment', internal_note: 'Private maximum',
      lines: [{ unit_price_paise: 34567, reference_quantity: 1 }] } })
})

test('incoming offer is reachable with recipient-only actions and separate legacy and Studio navigation', async ({ page }) => {
  await fixture(page, 'incoming')
  await page.goto(base)
  await expect(page.getByRole('link', { name: 'Custom Studio quotations' })).toHaveAttribute('href', '/admin/custom-studio/quotations')
  await expect(page.getByRole('link', { name: 'Legacy custom-request quotes' })).toHaveAttribute('href', `${base}/legacy`)
  await page.getByRole('link', { name: 'CSQ-11' }).click()
  await expect(page.getByRole('button', { name: 'Create counteroffer' })).toBeVisible()
  await expect(page.getByRole('button', { name: 'Accept latest offer' })).toBeVisible()
  await expect(page.getByRole('button', { name: 'Withdraw offer' })).toHaveCount(0)
  await page.getByRole('button', { name: 'Create counteroffer' }).click()
  await expect(page.getByLabel('Unit supply price (INR)')).toHaveValue('345.67')
})

test('Admin prints the exact accepted version and applies agreed terms explicitly', async ({ page }) => {
  const commands = await fixture(page, 'accepted')
  await page.goto(`${base}/${quote}`)
  const print = page.getByRole('link', { name: 'Printable quotation' })
  await expect(print).toHaveAttribute('href', `${base}/${quote}/print/${version}`)
  await page.goto(`${base}/${quote}/print/${version}`)
  await expect(page.getByRole('heading', { name: 'Commercial Supply Quotation — Not a Tax Invoice or Purchase Order' })).toBeVisible()
  await expect(page.getByText('CSQ-11 · Version 1 · Accepted')).toBeVisible()
  await expect(page.getByText('Private purchasing notes')).toHaveCount(0)
  await page.emulateMedia({ media: 'print' })
  await expect(page.getByRole('navigation', { name: 'Admin navigation' })).toBeHidden()
  const document = await page.pdf({ format: 'A4' })
  expect(document.subarray(0, 4).toString()).toBe('%PDF')
  await page.emulateMedia({ media: 'screen' })
  await page.getByRole('link', { name: 'Back to quotation' }).click()
  await page.getByRole('button', { name: 'Apply agreed terms' }).click()
  const dialog = page.getByRole('dialog', { name: 'Apply agreed terms' })
  await dialog.getByRole('combobox', { name: 'Intended catalogue product' }).selectOption(product)
  await dialog.getByRole('button', { name: 'Apply agreed terms' }).click()
  await expect(page.getByRole('link', { name: /Applied.*assignment/ })).toBeVisible()
  expect(commands[0]).toMatchObject({ action: 'apply', expected_version: version,
    body: { line_id: line, product_id: product, expected_assignment_id: null } })
})

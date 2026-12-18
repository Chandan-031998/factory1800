import { expect, test, type Page } from '@playwright/test'

const project = process.env.E2E_SUPABASE_REF ?? 'xfrrpvwaenbagwdguxbn'
const vendor = 'd5200000-0000-4000-8000-000000000001'
const category = 'd5200000-0000-4000-8000-000000000002'
const parent = 'd5200000-0000-4000-8000-000000000003'
const request = 'd5200000-0000-4000-8000-000000000004'
const document = 'd5200000-0000-4000-8000-000000000005'
const actor = 'd5200000-0000-4000-8000-000000000006'
const user = { id: actor, aud: 'authenticated', app_metadata: {}, user_metadata: {}, email: 'admin@example.test' }
const base = '/admin/vendors/categories'
const timestamp = '2026-12-18T06:00:00Z'

async function fixture(page: Page, initial = 'submitted') {
  const expires = Math.floor(Date.now() / 1000) + 3600
  const encode = (value: object) => Buffer.from(JSON.stringify(value)).toString('base64url')
  const session = {
    access_token: `${encode({ alg: 'none' })}.${encode({ sub: user.id, role: 'authenticated', aal: 'aal2', exp: expires })}.fixture`,
    refresh_token: 'fixture', expires_at: expires, user,
  }
  await page.addInitScript(({ key, session }) => localStorage.setItem(key, JSON.stringify(session)),
    { key: `sb-${project}-auth-token`, session })
  let state = initial
  let revision = 1
  let verified = false
  const actions: Record<string, unknown>[] = []
  const filters: Record<string, string | null>[] = []
  const signs: Record<string, unknown>[] = []
  const events = [{ id: 1, action: 'submit', state, version: 1, reason: null as string | null, actor_id: actor, created_at: timestamp }]
  const docs = () => [{
    id: document, vendor_id: vendor, vendor_name: 'Fixture Textiles Ltd', document_type: 'certificate', filename: 'certificate.pdf',
    created_at: timestamp, category_request_id: request, request_reference: 'CAT-52', preview_available: true, mime_type: 'application/pdf',
    expires_on: verified ? '2099-12-18' : null, expiry_required: true, status: verified ? 'verified' : 'pending', size_bytes: '6800',
    replaces_document_id: 'd5200000-0000-4000-8000-000000000007', review_note: verified ? 'Evidence checked' : null,
  }]
  await page.route('https://*.supabase.co/**', async route => {
    const url = new URL(route.request().url())
    const path = url.pathname
    const endpoint = path.split('/').at(-1)
    let value: unknown = []
    if (path.endsWith('/auth/v1/user')) value = user
    else if (endpoint === 'get_my_roles') value = ['admin']
    else if (endpoint === 'admin_vendor_queue_count') value = 0
    else if (endpoint === 'categories') value = [
      { id: parent, name: 'Jewellery', parent_id: null }, { id: category, name: 'Earrings', parent_id: parent },
    ]
    else if (endpoint === 'admin_vendor_list') value = { rows: [{ id: vendor, store_name: 'Fixture Textiles', business_name: 'Fixture Textiles Ltd' }], count: 1 }
    else if (endpoint === 'admin_vendor_profile') value = { account: { business_name: 'Fixture Textiles Ltd' } }
    else if (endpoint === 'vendor_category_request_list') {
      const input = route.request().postDataJSON()
      filters.push(input)
      value = {
        count: 1, counts: { all: 1, pending: 1, under_review: 0, corrections_requested: 0, approved: 0, rejected: 0, history: 0 },
        rows: [{ id: request, reference: 'CAT-52', vendor_id: vendor, state, business_name: 'Fixture Textiles Ltd',
          approved_categories: ['Sarees'], category_name: 'Earrings', parent_name: 'Jewellery', reason: 'Expand into silver earrings',
          submitted_at: timestamp, updated_at: timestamp, ready: verified }],
      }
    } else if (endpoint === 'vendor_category_request_detail') value = {
      id: request, vendor_id: vendor, category_id: category, reference: 'CAT-52', state, revision, vendor_name: 'Fixture Textiles Ltd',
      vendor_status: 'approved', category: { name: 'Earrings', parent_name: 'Jewellery' },
      approved_categories: [{ id: parent, name: 'Sarees' }], submitted_at: timestamp,
      allowed_actions: state === 'submitted' ? ['start'] : state === 'under_review' ? ['approve', 'corrections', 'reject'] : [],
      checklist: { blockers: verified ? [] : ['Verify required document: certificate'],
        requirements: [{ document_type: 'certificate', filename: 'certificate.pdf', expiry_required: true, state: verified ? 'verified' : 'unverified' }] },
      versions: [{ version: 1, reason: 'Expand into silver earrings', examples: 'Silver studs', submitted_at: timestamp,
        checklist: { requirements: [] }, document_ids: [document] }],
      documents: docs(), events,
    }
    else if (endpoint === 'vendor_category_request_command') {
      const input = route.request().postDataJSON()
      actions.push(input)
      state = { start: 'under_review', corrections: 'corrections_requested', approve: 'approved', reject: 'rejected' }[input.action as string] ?? state
      revision += 1
      events.unshift({ id: revision, action: input.action, state, version: 1, reason: input.body.reason, actor_id: actor, created_at: timestamp })
      value = { id: request, state, revision }
    } else if (endpoint === 'admin_review_vendor_evidence_dated') {
      actions.push(route.request().postDataJSON())
      verified = true
    } else if (endpoint === 'admin_vendor_documents') value = { count: 1, rows: docs() }
    else if (endpoint === 'vendor-verification-document') {
      const input = route.request().postDataJSON()
      signs.push(input)
      value = { signed_url: `${url.origin}/storage/v1/object/sign/private-fixture/${vendor}/certificate.pdf?token=fixture${input.download ? '&download=certificate.pdf' : ''}`,
        mime_type: 'application/pdf', expires_in: 60 }
    } else if (path.includes('/object/sign/')) {
      const headers = url.searchParams.has('download') ? { 'Content-Disposition': 'attachment; filename="certificate.pdf"' } : {}
      return route.fulfill({ contentType: 'application/pdf', headers, body: '%PDF-1.4\n%%EOF' })
    }
    await route.fulfill({ contentType: 'application/json', body: JSON.stringify(value) })
  })
  return { actions, filters, signs }
}

test('Admin filters expanded categories and requests corrections with a reason', async ({ page }) => {
  const { actions, filters } = await fixture(page)
  await page.goto(base)
  await expect(page.getByRole('button', { name: 'Total requests (1)', exact: true })).toBeVisible()
  await page.getByRole('combobox', { name: 'Vendor', exact: true }).selectOption(vendor)
  await page.getByRole('combobox', { name: 'Category', exact: true }).selectOption(parent)
  await page.getByRole('combobox', { name: 'Subcategory', exact: true }).selectOption(category)
  await page.getByLabel('Submitted from').fill('2026-12-01')
  await page.getByRole('button', { name: 'Pending (1)', exact: true }).click()
  await expect.poll(() => filters.at(-1)).toMatchObject({ supplier: vendor, category, status_filter: 'pending', from_date: '2026-12-01' })
  await page.getByRole('link', { name: 'View request CAT-52' }).click()
  await expect(page.getByText('Silver studs', { exact: true }).first()).toBeVisible()
  await page.getByRole('button', { name: 'Start review' }).click()
  await page.getByRole('dialog').getByRole('button', { name: 'Start review' }).click()
  await expect(page.getByRole('button', { name: 'Approve category' })).toBeDisabled()
  await page.getByRole('button', { name: 'Request corrections' }).click()
  const dialog = page.getByRole('dialog', { name: 'Request corrections' })
  await expect(dialog.getByRole('button', { name: 'Request corrections' })).toBeDisabled()
  await dialog.getByLabel('Reason').fill('Provide current certification')
  await dialog.getByRole('button', { name: 'Request corrections' }).click()
  await expect(page.getByText('Provide current certification')).toBeVisible()
  expect(actions).toMatchObject([
    { action: 'start', expected_revision: 1, target: request },
    { action: 'corrections', expected_revision: 2, body: { reason: 'Provide current certification' } },
  ])
  expect(actions[1].request_id).toMatch(/^[a-f0-9-]{36}$/)
})

test('Admin verifies an expiring document before approving its category', async ({ page }) => {
  const { actions } = await fixture(page, 'under_review')
  await page.setViewportSize({ width: 390, height: 844 })
  await page.goto(`${base}/${request}`)
  await expect(page.getByRole('button', { name: 'Approve category' })).toBeDisabled()
  await page.getByRole('button', { name: 'Verify', exact: true }).click()
  const review = page.getByRole('dialog', { name: 'Verify document' })
  await expect(review.getByRole('button', { name: 'Verify document' })).toBeDisabled()
  await review.getByLabel('Document expiry date').fill('2099-12-18')
  await review.getByRole('button', { name: 'Verify document' }).click()
  await page.getByRole('button', { name: 'Approve category' }).click()
  await page.getByRole('dialog').getByRole('button', { name: 'Approve category' }).click()
  await expect(page.getByRole('button', { name: 'Approve category' })).toHaveCount(0)
  expect(actions).toMatchObject([{ operation: 'verify_document', valid_until: '2099-12-18', evidence: document }, { action: 'approve', expected_revision: 1 }])
})

test('Admin document queue uses a short-lived private preview and exposes replacement history', async ({ page }) => {
  const { signs } = await fixture(page)
  await page.goto('/admin/vendors/documents')
  await expect(page.getByRole('link', { name: 'Previous document' })).toHaveAttribute('href', /#document-/)
  await page.getByRole('button', { name: 'Preview or download' }).click()
  const preview = page.getByRole('dialog', { name: 'certificate.pdf' })
  await expect(preview.locator('iframe')).toHaveAttribute('src', /\/object\/sign\/private-fixture\//)
  await expect(preview.locator('iframe')).toHaveAttribute('sandbox', '')
  const downloaded = page.waitForEvent('download')
  await preview.getByRole('button', { name: 'Download' }).click()
  expect((await downloaded).suggestedFilename()).toBe('certificate.pdf')
  expect(signs).toEqual([
    { evidence_id: document, side: 'admin', download: false },
    { evidence_id: document, side: 'admin', download: true },
  ])
})

import assert from 'node:assert/strict'
import { handleInvoiceRequest, type InvoiceAccess } from './request.ts'

const orderId = '19860000-0000-4000-8000-000000000001'
const vendorUser = '19800000-0000-4000-8000-000000000001'
const archivedPath = '19000000-0000-4000-8000-000000000001/fixture-supplier.pdf'

function post(payload: object = { vendor_order_id: orderId }, token = 'verified-fixture') {
  return new Request('http://local/vendor-catalog-invoice', {
    method: 'POST',
    headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
    body: JSON.stringify(payload),
  })
}

function fixture() {
  const calls: unknown[][] = []
  const access: InvoiceAccess = {
    authenticate: token => {
      calls.push(['authenticate', token])
      return Promise.resolve(vendorUser)
    },
    resolve: (target, actor) => {
      calls.push(['resolve', target, actor])
      return Promise.resolve(archivedPath)
    },
    sign: (path, seconds) => {
      calls.push(['sign', path, seconds])
      return Promise.resolve('http://local/signed-fixture')
    },
  }
  return { access, calls }
}

Deno.test('signs the authorized archived path for 60 seconds and disables caching', async () => {
  const { access, calls } = fixture()
  const result = await handleInvoiceRequest(post(), access)
  assert.equal(result.status, 200)
  assert.equal(result.headers.get('cache-control'), 'private, no-store')
  assert.deepEqual(await result.json(), { signed_url: 'http://local/signed-fixture', expires_in: 60 })
  assert.deepEqual(calls, [
    ['authenticate', 'verified-fixture'], ['resolve', orderId, vendorUser], ['sign', archivedPath, 60],
  ])
})

Deno.test('blocks missing and invalid bearer credentials before lookup', async () => {
  const { access, calls } = fixture()
  const missing = await handleInvoiceRequest(post(undefined, ''), access)
  assert.equal(missing.status, 401)
  assert.deepEqual(calls, [])
  access.authenticate = () => Promise.resolve(null)
  assert.equal((await handleInvoiceRequest(post(), access)).status, 401)
  assert.deepEqual(calls, [])
})

Deno.test('rejects invalid UUIDs, storage overrides and identity overrides', async () => {
  const { access, calls } = fixture()
  for (const payload of [
    { vendor_order_id: '../file.pdf' }, { vendor_order_id: orderId, bucket: 'other' },
    { vendor_order_id: orderId, path: archivedPath }, { vendor_order_id: orderId, actor: vendorUser },
  ]) {
    assert.equal((await handleInvoiceRequest(post(payload), access)).status, 400)
  }
  assert.ok(calls.every(([action]) => action === 'authenticate'))
})

Deno.test('uses the same response when authorization fails or the PDF disappears', async () => {
  const { access, calls } = fixture()
  const denied = await handleInvoiceRequest(post(), { ...access, resolve: () => Promise.resolve(null) })
  assert.deepEqual(calls, [['authenticate', 'verified-fixture']])
  const missing = await handleInvoiceRequest(post(), { ...access, sign: () => Promise.resolve(null) })
  assert.equal(denied.status, 404)
  assert.equal(missing.status, 404)
  assert.deepEqual(await denied.json(), await missing.json())
})

Deno.test('returns a generic failure without disclosing signer internals', async () => {
  const { access } = fixture()
  const result = await handleInvoiceRequest(post(), {
    ...access, sign: () => Promise.reject(new Error(archivedPath)),
  })
  assert.equal(result.status, 503)
  assert.deepEqual(await result.json(), { error: 'Invoice service unavailable' })
})

Deno.test('handles preflight and rejects other methods without authorization calls', async () => {
  const { access, calls } = fixture()
  const preflight = await handleInvoiceRequest(new Request('http://local', { method: 'OPTIONS' }), access)
  assert.equal(preflight.status, 204)
  assert.equal((await handleInvoiceRequest(new Request('http://local'), access)).status, 405)
  assert.deepEqual(calls, [])
})

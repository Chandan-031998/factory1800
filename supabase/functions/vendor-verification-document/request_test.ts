import assert from 'node:assert/strict'
import { verificationDocument } from './request.ts'

const evidenceId = '00000000-0000-4000-8000-000000000001'
const actorId = '00000000-0000-4000-8000-000000000002'
const evidence = { bucket: 'fixture-private', path: 'tenant/verification.pdf', filename: 'verification.pdf', mime_type: 'application/pdf' }
const validBody = { evidence_id: evidenceId, side: 'admin' }
const request = (body: object, token = 'valid') => new Request('http://localhost/document', {
  method: 'POST',
  headers: token ? { Authorization: `Bearer ${token}` } : {},
  body: JSON.stringify(body),
})
const access = {
  authenticate: async (token: string) => token === 'valid' ? { id: actorId, aal: 'aal2' as const } : null,
  resolve: async () => evidence,
  sign: async () => 'https://fixture.test/signed-token',
}

Deno.test('uses the verified identity and scoped evidence for a short-lived download', async () => {
  const response = await verificationDocument(request({ ...validBody, download: true }), {
    ...access,
    async resolve(id, actor, side) {
      assert.equal(id, evidenceId)
      assert.deepEqual(actor, { id: actorId, aal: 'aal2' })
      assert.equal(side, 'admin')
      return evidence
    },
    async sign(original, seconds, download) {
      assert.equal(original, evidence)
      assert.equal(seconds, 60)
      assert.equal(download, true)
      return 'https://fixture.test/download'
    },
  })
  assert.equal(response.status, 200)
  assert.equal(response.headers.get('cache-control'), 'private, no-store')
  assert.deepEqual(await response.json(), { signed_url: 'https://fixture.test/download', expires_in: 60, mime_type: 'application/pdf' })
})

Deno.test('rejects missing authentication and client-provided authority or locations', async () => {
  const guarded = { ...access, resolve: async () => { assert.fail('Invalid requests must not reach the locator') } }
  assert.equal((await verificationDocument(request(validBody, ''), guarded)).status, 401)
  assert.equal((await verificationDocument(request(validBody, 'invalid'), guarded)).status, 401)
  for (const override of [{ path: evidence.path }, { actor: actorId }, { aal: 'aal2' }, { bucket: evidence.bucket },
    { evidence_id: 'invalid' }, { side: 'service' }, { download: 'true' }]) {
    assert.equal((await verificationDocument(request({ ...validBody, ...override }), guarded)).status, 400)
  }
})

Deno.test('gives the same denial for an inaccessible record and a missing signing object', async () => {
  const forbidden = await verificationDocument(request(validBody), {
    ...access,
    resolve: async () => null,
    sign: async () => { assert.fail('Denied records must not be signed') },
  })
  const missing = await verificationDocument(request(validBody), { ...access, sign: async () => null })
  assert.equal(forbidden.status, 404)
  assert.equal(missing.status, 404)
  assert.deepEqual(await forbidden.json(), await missing.json())
})

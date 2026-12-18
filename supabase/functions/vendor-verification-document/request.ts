const headers = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, x-client-info, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Cache-Control': 'private, no-store',
}
const uuid = /^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i
const respond = (status: number, body: object) => Response.json(body, { status, headers })

type Identity = { id: string; aal: 'aal1' | 'aal2' }
type Evidence = { bucket: string; path: string; mime_type: string; filename: string }
type DocumentAccess = {
  authenticate(token: string): Promise<Identity | null>
  resolve(evidence: string, identity: Identity, side: 'admin' | 'vendor'): Promise<Evidence | null>
  sign(evidence: Evidence, seconds: number, download: boolean): Promise<string | null>
}

export async function verificationDocument(request: Request, access: DocumentAccess) {
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers })
  if (request.method !== 'POST') return respond(405, { error: 'Method unavailable' })
  const token = request.headers.get('Authorization')?.match(/^Bearer (\S+)$/i)?.[1]
  if (!token) return respond(401, { error: 'Sign in to access the document' })

  try {
    const identity = await access.authenticate(token)
    if (!identity) return respond(401, { error: 'Sign in to access the document' })
    const body = await request.json().catch(() => null)
    if (!body || typeof body !== 'object'
      || Object.keys(body).some(key => !['evidence_id', 'side', 'download'].includes(key))
      || typeof body.evidence_id !== 'string' || !uuid.test(body.evidence_id)
      || (body.side !== 'admin' && body.side !== 'vendor')
      || (body.download !== undefined && typeof body.download !== 'boolean')) {
      return respond(400, { error: 'Invalid document request' })
    }

    const evidence = await access.resolve(body.evidence_id, identity, body.side)
    if (!evidence) return respond(404, { error: 'Document unavailable' })
    const url = await access.sign(evidence, 60, body.download === true)
    if (!url) return respond(404, { error: 'Document unavailable' })
    return respond(200, { signed_url: url, expires_in: 60, mime_type: evidence.mime_type })
  } catch {
    return respond(503, { error: 'Document service unavailable' })
  }
}

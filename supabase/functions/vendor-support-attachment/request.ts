const headers = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, x-client-info, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Cache-Control': 'private, no-store',
}
const uuid = /^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i
const respond = (status: number, body: object) => Response.json(body, { status, headers })
type Identity = { id: string; aal: string }
type Original = { path: string; filename: string; mime_type: string; size_bytes: number }

export type SupportSigning = {
  authenticate: (token: string) => Promise<Identity | null>
  resolve: (ticket: string, attachment: string, identity: Identity) => Promise<Original | null>
  sign: (original: Original, download: boolean, expires: number) => Promise<string | null>
}

export async function supportAttachment(request: Request, service: SupportSigning) {
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers })
  if (request.method !== 'POST') return respond(405, { error: 'Method unavailable' })
  const token = request.headers.get('Authorization')?.match(/^Bearer (\S+)$/i)?.[1]
  if (!token) return respond(401, { error: 'Sign in to access the attachment' })
  try {
    const identity = await service.authenticate(token)
    if (!identity) return respond(401, { error: 'Sign in to access the attachment' })
    const body = await request.json().catch(() => null)
    if (!body || typeof body !== 'object' || Object.keys(body).some(key => !['ticket_id','attachment_id','download'].includes(key))
      || typeof body.ticket_id !== 'string' || !uuid.test(body.ticket_id) || typeof body.attachment_id !== 'string' || !uuid.test(body.attachment_id)
      || (body.download !== undefined && typeof body.download !== 'boolean')) return respond(400, { error: 'Invalid attachment request' })
    const original = await service.resolve(body.ticket_id, body.attachment_id, identity)
    if (!original) return respond(404, { error: 'Attachment unavailable' })
    const signedUrl = await service.sign(original, body.download === true || original.mime_type === 'application/pdf', 60)
    if (!signedUrl) return respond(404, { error: 'Attachment unavailable' })
    return respond(200, { signed_url:signedUrl, expires_in:60, mime_type:original.mime_type, filename:original.filename })
  } catch {
    return respond(503, { error: 'Attachment service unavailable' })
  }
}

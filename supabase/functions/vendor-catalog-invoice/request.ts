const headers = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, x-client-info, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Cache-Control': 'private, no-store',
}
const expiresIn = 60
const unavailable = () => respond({ error: 'Invoice unavailable' }, 404)
const respond = (body: object, status: number) => Response.json(body, { status, headers })

export type InvoiceAccess = {
  authenticate(token: string): Promise<string | null>
  resolve(orderId: string, userId: string): Promise<string | null>
  sign(path: string, seconds: number): Promise<string | null>
}

export async function handleInvoiceRequest(request: Request, access: InvoiceAccess) {
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers })
  if (request.method !== 'POST') return respond({ error: 'Method not allowed' }, 405)

  const token = request.headers.get('authorization')?.match(/^Bearer (\S+)$/i)?.[1]
  if (!token) return respond({ error: 'Sign in to continue' }, 401)

  try {
    const userId = await access.authenticate(token)
    if (!userId) return respond({ error: 'Sign in to continue' }, 401)

    const payload: unknown = await request.json().catch(() => null)
    if (!payload || typeof payload !== 'object' || Object.keys(payload).length !== 1 ||
        !('vendor_order_id' in payload) || typeof payload.vendor_order_id !== 'string' ||
        !/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/i.test(payload.vendor_order_id)) {
      return respond({ error: 'Invalid invoice request' }, 400)
    }

    const path = await access.resolve(payload.vendor_order_id, userId)
    if (!path) return unavailable()

    const signedUrl = await access.sign(path, expiresIn)
    if (!signedUrl) return unavailable()
    return respond({ signed_url: signedUrl, expires_in: expiresIn }, 200)
  } catch {
    return respond({ error: 'Invoice service unavailable' }, 503)
  }
}

import { createClient } from 'npm:@supabase/supabase-js@2.120.0'

const bucket = 'customisation-references'

async function validSecret(input: string, expected: string) {
  if (!input || !expected) return false
  const encoder = new TextEncoder()
  const [received, configured] = await Promise.all([input, expected].map(async (value) =>
    new Uint8Array(await crypto.subtle.digest('SHA-256', encoder.encode(value)))))
  return received.reduce((difference, value, index) => difference | (value ^ configured[index]), 0) === 0
}

Deno.serve(async (request) => {
  if (request.method !== 'POST') return new Response('Method not allowed', { status: 405, headers: { Allow: 'POST' } })
  const secret = Deno.env.get('CUSTOMISATION_CLEANUP_SECRET') ?? ''
  if (!await validSecret(request.headers.get('x-customisation-cleanup-secret') ?? '', secret)) {
    return new Response('Unauthorized', { status: 401 })
  }
  const url = Deno.env.get('SUPABASE_URL')
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  if (!url || !serviceKey) return new Response('Cleanup configuration unavailable', { status: 503 })

  const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } })
  const { data, error } = await admin.rpc('customisation_claim_cleanup', { batch_size: 100 })
  if (error) return new Response('Could not claim expired uploads', { status: 503 })

  const rows = (data ?? []) as { id: string; object_path: string }[]
  if (!rows.length) return Response.json({ cleaned: 0 })
  const removal = await admin.storage.from(bucket).remove(rows.map(({ object_path }) => object_path))
  if (removal.error) return new Response('Storage cleanup could not be completed', { status: 503 })

  const results = await Promise.all(rows.map(({ id }) => admin.rpc('customisation_finish_cleanup', { attachment: id })))
  const failed = results.filter((result) => result.error).length
  return Response.json({ cleaned: rows.length - failed, failed }, { status: failed ? 503 : 200 })
})

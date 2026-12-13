import { createClient } from 'npm:@supabase/supabase-js@2.120.0'

const maxFileSize = 5 * 1024 * 1024
const types: Record<string, string> = { 'image/jpeg': 'jpg', 'image/png': 'png', 'application/pdf': 'pdf' }
const headers = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, x-client-info, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Cache-Control': 'private, no-store',
}
const json = (value: unknown, status = 200) => Response.json(value, { status, headers })

async function matchesType(file: File) {
  const start = new Uint8Array(await file.slice(0, 8).arrayBuffer())
  const signature = file.type === 'image/jpeg' ? [255, 216, 255] :
    file.type === 'image/png' ? [137, 80, 78, 71, 13, 10, 26, 10] : [37, 80, 68, 70, 45]
  return signature.every((byte, index) => start[index] === byte)
}

Deno.serve(async request => {
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers })
  if (request.method !== 'POST') return json({ error: 'Method not allowed' }, 405)
  const url = Deno.env.get('SUPABASE_URL')
  const key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  if (!url || !key) return json({ error: 'Complaint service is unavailable' }, 503)
  const limit = 2 * maxFileSize + 64 * 1024
  const stream = request.body?.getReader()
  if (!stream) return json({ error: 'Enter your complaint details' }, 400)
  const chunks: Uint8Array[] = []
  let size = 0
  try {
    while (true) {
      const { value, done } = await stream.read()
      if (done) break
      size += value.byteLength
      if (size > limit) {
        await stream.cancel()
        return json({ error: 'Attachments are too large' }, 413)
      }
      chunks.push(value)
    }
  } catch { return json({ error: 'Unable to read this submission' }, 400) }
  const data = await new Response(new Blob(chunks.map(chunk => new Uint8Array(chunk))), {
    headers: { 'content-type': request.headers.get('content-type') ?? '' },
  }).formData().catch(() => null)
  if (!data) return json({ error: 'Enter your complaint details' }, 400)
  const field = (name: string) => typeof data.get(name) === 'string' ? String(data.get(name)).trim() : ''
  const name = field('name'), email = field('email').toLowerCase(), mobile = field('mobile')
  const orderReference = field('order_reference'), category = field('category'), description = field('description')
  if (name.length < 2 || name.length > 160 || email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) ||
      !/^\+?[0-9][0-9 ()-]{5,23}$/.test(mobile) || orderReference.length > 100 ||
      !['Order or delivery','Product quality','Return or refund','Payment','Privacy','Other'].includes(category) ||
      description.length < 10 || description.length > 6000) return json({ error: 'Check the complaint details and try again' }, 400)
  const files = data.getAll('attachments').filter((item): item is File => item instanceof File && item.size > 0)
  if (files.length > 2 || files.some(file => file.size > maxFileSize || !Object.hasOwn(types, file.type)) ||
      !(await Promise.all(files.map(matchesType))).every(Boolean)) {
    return json({ error: 'Attach up to two JPEG, PNG or PDF files, each up to 5 MB' }, 400)
  }
  const admin = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } })
  const id = crypto.randomUUID()
  const attachments: Array<{ path: string; name: string }> = []
  const bucket = admin.storage.from('grievance-evidence')
  try {
    for (const file of files) {
      const path = `${id}/${crypto.randomUUID()}.${types[file.type]}`
      const { error } = await bucket.upload(path, file, { contentType: file.type, upsert: false })
      if (error) throw error
      attachments.push({ path, name: file.name.slice(0, 160) })
    }
    const { data: row, error } = await admin.from('grievance_complaints').insert({
      id, name, email, mobile, order_reference: orderReference || null, category, description, attachments,
    }).select('reference,name,email,mobile,order_reference,category,description,created_at,acknowledgement_due,resolution_due').single()
    if (error) throw error
    return json({ ...row, attachments: attachments.map(file => file.name) }, 201)
  } catch (error) {
    if (attachments.length) {
      // A transport error can occur after a successful insert. Retain evidence when the insert may have committed.
      const lookup = await admin.from('grievance_complaints').select('id').eq('id', id).maybeSingle()
      if (!lookup.error && !lookup.data) await bucket.remove(attachments.map(file => file.path))
    }
    return (error as { code?: string }).code === '54000'
      ? json({ error: 'Too many complaints were submitted for this email. Try again later.' }, 429)
      : json({ error: 'The complaint could not be recorded. Please try again.' }, 503)
  }
})

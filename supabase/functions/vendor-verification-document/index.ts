import { createClient } from 'npm:@supabase/supabase-js@2.120.0'
import { verificationDocument } from './request.ts'

Deno.serve(request => {
  const url = Deno.env.get('SUPABASE_URL')
  const anon = Deno.env.get('SUPABASE_ANON_KEY')
  const key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  const options = { auth: { persistSession: false, autoRefreshToken: false } }
  const service = url && key ? createClient(url, key, options) : null

  return verificationDocument(request, {
    async authenticate(token) {
      if (!url || !anon || !service) throw new Error('Document service configuration unavailable')
      const client = createClient(url, anon, options)
      const { data, error } = await client.auth.getUser(token)
      if (error && (!error.status || error.status >= 500)) throw error
      if (!data.user) return null
      // Auth has verified the exact bearer token before its AAL is read.
      const claims = JSON.parse(atob(token.split('.')[1].replaceAll('-', '+').replaceAll('_', '/')))
      return { id: data.user.id, aal: claims.aal === 'aal2' ? 'aal2' : 'aal1' }
    },
    async resolve(evidence, identity, side) {
      const { data, error } = await service!.rpc('vendor_verification_document_signing_location', {
        evidence, actor: identity.id, aal: identity.aal, side,
      }).maybeSingle<{ bucket: string; path: string; mime_type: string; filename: string }>()
      if (error) throw error
      return data
    },
    async sign(evidence, seconds, download) {
      const { data, error } = await service!.storage.from(evidence.bucket)
        .createSignedUrl(evidence.path, seconds, { download: download ? evidence.filename : false })
      if (error && 'statusCode' in error && ['404', 'NoSuchKey'].includes(String(error.statusCode))) return null
      if (error) throw error
      return data.signedUrl
    },
  })
})

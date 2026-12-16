import { createClient } from 'npm:@supabase/supabase-js@2.120.0'
import { handleInvoiceRequest } from './request.ts'

Deno.serve(request => {
  const url = Deno.env.get('SUPABASE_URL')
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY')
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  const options = { auth: { persistSession: false, autoRefreshToken: false } }
  const service = url && serviceKey ? createClient(url, serviceKey, options) : null

  return handleInvoiceRequest(request, {
    async authenticate(token) {
      if (!url || !anonKey || !service) throw new Error('Missing invoice service configuration')
      const caller = createClient(url, anonKey, options)
      const { data, error } = await caller.auth.getUser(token)
      if (error && (!error.status || error.status >= 500)) throw error
      return data.user?.id ?? null
    },
    async resolve(orderId, userId) {
      const { data, error } = await service!.rpc('vendor_catalog_invoice_path', { target: orderId, actor: userId })
      if (error) throw error
      return data
    },
    async sign(path, seconds) {
      const { data, error } = await service!.storage.from('return-attachments')
        .createSignedUrl(path, seconds, { download: 'supplier-invoice.pdf' })
      if (error) {
        if ('statusCode' in error && ['404', 'NoSuchKey'].includes(String(error.statusCode))) return null
        throw error
      }
      return data.signedUrl
    },
  })
})

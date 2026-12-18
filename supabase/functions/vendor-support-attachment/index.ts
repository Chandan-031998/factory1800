import { createClient } from 'npm:@supabase/supabase-js@2.120.0'
import { supportAttachment } from './request.ts'

Deno.serve(request => {
  const url = Deno.env.get('SUPABASE_URL')
  const anon = Deno.env.get('SUPABASE_ANON_KEY')
  const key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  const options = { auth: { persistSession:false, autoRefreshToken:false } }
  const service = url && key ? createClient(url,key,options) : null

  return supportAttachment(request,{
    async authenticate(token) {
      if (!url || !anon || !service) throw new Error('Attachment service configuration unavailable')
      const client = createClient(url,anon,options)
      const { data, error } = await client.auth.getUser(token)
      if (error && (!error.status || error.status >= 500)) throw error
      if (!data.user) return null
      // Auth has verified this exact JWT; extract its authentication assurance level.
      const payload = token.split('.')[1]?.replaceAll('-','+').replaceAll('_','/')
      const aal = payload ? JSON.parse(atob(payload)).aal : undefined
      return { id:data.user.id, aal:aal === 'aal2' ? 'aal2' : 'aal1' }
    },
    async resolve(ticket,attachment,identity) {
      const { data,error } = await service!.rpc('vendor_support_attachment_location',{
        target:ticket,attachment,actor:identity.id,aal:identity.aal,
      })
      if (error) throw error
      return data
    },
    async sign(file,download,expires) {
      const { data,error } = await service!.storage.from('vendor-support-attachments')
        .createSignedUrl(file.path,expires,{ download:download ? file.filename : false })
      if (error && 'statusCode' in error && ['404','NoSuchKey'].includes(String(error.statusCode))) return null
      if (error) throw error
      return data.signedUrl
    },
  })
})

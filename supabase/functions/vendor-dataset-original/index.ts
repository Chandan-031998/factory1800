import { createClient } from 'npm:@supabase/supabase-js@2.120.0'
import { datasetOriginal } from './request.ts'

Deno.serve(request=>{
  const url = Deno.env.get('SUPABASE_URL')
  const anon = Deno.env.get('SUPABASE_ANON_KEY')
  const key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  const options = {auth:{persistSession:false,autoRefreshToken:false}}
  const service = url && key ? createClient(url,key,options) : null
  return datasetOriginal(request,{
    async authenticate(token) {
      if (!url || !anon || !service) throw new Error('Original media service configuration unavailable')
      const {data,error} = await createClient(url,anon,options).auth.getUser(token)
      if (error && (!error.status || error.status>=500)) throw error
      if (!data.user) return null
      const part = token.split('.')[1].replaceAll('-','+').replaceAll('_','/')
      const claims = JSON.parse(atob(part.padEnd(Math.ceil(part.length/4)*4,'=')))
      return {id:data.user.id,aal:claims.aal}
    },
    async resolve(media_id,identity) {
      const {data,error} = await service!.rpc('admin_dataset_original_location',{media_id,actor:identity.id,aal:identity.aal})
        .maybeSingle<{bucket:string;path:string;mime_type:string}>()
      if (error) throw error
      return data
    },
    fetchObject(location,signal) {
      const object = [location.bucket,...location.path.split('/')].map(encodeURIComponent).join('/')
      return fetch(new URL(`/storage/v1/object/authenticated/${object}`,url),{
        headers:{Authorization:`Bearer ${key}`,apikey:key!},signal,redirect:'error',
      })
    },
  })
})

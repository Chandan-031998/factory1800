import { createClient } from 'npm:@supabase/supabase-js@2.120.0'
import { writeStudioPdf, type StudioDocument } from './document.ts'

const headers = {
  'Access-Control-Allow-Origin':'*',
  'Access-Control-Allow-Headers':'authorization, apikey, x-client-info, content-type',
  'Access-Control-Allow-Methods':'POST, OPTIONS',
  'Cache-Control':'private, no-store',
}
const fail = (message: string, status: number) => Response.json({error:message},{status,headers})
Deno.serve(async request => {
  if (request.method==='OPTIONS') return new Response(null,{status:204,headers})
  if (request.method!=='POST') return fail('Method not allowed',405)
  const authorization = request.headers.get('authorization')
  if (!authorization?.startsWith('Bearer ')) return fail('Sign in to continue',401)
  const origin = Deno.env.get('SUPABASE_URL'), key = Deno.env.get('SUPABASE_ANON_KEY')
  if (!origin || !key) return fail('Document service is unavailable',503)
  const caller = createClient(origin,key,{global:{headers:{Authorization:authorization}},auth:{persistSession:false,autoRefreshToken:false}})
  const {data:{user}} = await caller.auth.getUser()
  if (!user) return fail('Sign in to continue',401)
  const payload = await request.json().catch(()=>null)
  if (!['invoice','receipt','refund','settlement','storefront-receipt','storefront-refund'].includes(payload?.kind) || typeof payload?.target!=='string' ||
      !/^[a-f\d]{8}(?:-[a-f\d]{4}){3}-[a-f\d]{12}$/i.test(payload.target)) return fail('Invalid document request',400)
  const procedure = payload.kind.startsWith('storefront-') ? 'storefront_payment_document' : 'studio_financial_document'
  const {data,error} = await caller.rpc(procedure,{kind:payload.kind,target:payload.target})
  if (error || !data) return fail(error?.code==='22023'?error.message:'Document unavailable for this account',error?.code==='22023'?409:404)
  try {
    const filename = `${payload.kind}-${String(data.number??data.reference).replace(/[^\w-]/g,'')}.pdf`
    return new Response(await writeStudioPdf(data as StudioDocument),{headers:{...headers,'Content-Type':'application/pdf',
      'Content-Disposition':`attachment; filename="${filename}"`}})
  } catch { return fail('Could not prepare the PDF',500) }
})

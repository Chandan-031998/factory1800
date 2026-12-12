import { createClient } from 'npm:@supabase/supabase-js@2.120.0'
import { createQuotationPdf, type QuotationDocument } from './quotation.ts'

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}
function fail(message: string, status: number) { return Response.json({ error: message }, { status, headers: cors }) }

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors })
  if (request.method !== 'POST') return fail('Method not allowed',405)
  const authorization = request.headers.get('Authorization')
  if (!authorization?.startsWith('Bearer ')) return fail('Authentication required',401)
  const origin = Deno.env.get('SUPABASE_URL')
  const key = Deno.env.get('SUPABASE_ANON_KEY')
  if (!origin || !key) return fail('Quotation service is unavailable',503)
  const caller = createClient(origin,key,{ global:{ headers:{ Authorization:authorization } },auth:{persistSession:false,autoRefreshToken:false} })
  const { data: identity,error: identityError } = await caller.auth.getUser()
  if (identityError || !identity.user) return fail('Authentication required',401)
  const body = await request.json().catch(() => null)
  const id = body?.quotation_id
  if (typeof id !== 'string' || !/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(id)) return fail('Quotation ID required',400)
  // The database builds a customer-safe document for an eligible owner or MFA administrator.
  const { data, error } = await caller.rpc('studio_quote_document',{target:id})
  if (error || !data) return fail('Quotation unavailable',404)
  try {
    const quotation = data as QuotationDocument
    const pdf = await createQuotationPdf(quotation)
    return new Response(new Uint8Array(pdf), { headers: {
      ...cors, 'Content-Type':'application/pdf','Cache-Control':'private, no-store',
      'Content-Disposition':`attachment; filename="${quotation.number.replace(/[^a-z0-9-]/gi,'')}.pdf"`,
    } })
  } catch { return fail('Quotation PDF could not be generated',500) }
})

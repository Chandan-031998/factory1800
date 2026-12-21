import { createClient } from 'npm:@supabase/supabase-js@2'

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type, idempotency-key',
}

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders })
  if (request.method !== 'POST') return Response.json({ error: 'Method not allowed' }, { status: 405, headers: corsHeaders })

  const authorization = request.headers.get('Authorization')
  if (!authorization) return Response.json({ error: 'Authentication required' }, { status: 401, headers: corsHeaders })

  const supabaseUrl = Deno.env.get('SUPABASE_URL')
  const publishableKey = Deno.env.get('SUPABASE_ANON_KEY')
  if (!supabaseUrl || !publishableKey) return Response.json({ error: 'Server configuration is incomplete' }, { status: 500, headers: corsHeaders })

  const client = createClient(supabaseUrl, publishableKey, { global: { headers: { Authorization: authorization } } })
  const { data: userData, error: userError } = await client.auth.getUser()
  if (userError || !userData.user) return Response.json({ error: 'Invalid session' }, { status: 401, headers: corsHeaders })

  try {
    const body = await request.json()
    const idempotencyKey = request.headers.get('Idempotency-Key') ?? body.idempotency_key
    if (typeof idempotencyKey !== 'string' || idempotencyKey.trim().length < 8) {
      return Response.json({ error: 'A valid Idempotency-Key is required' }, { status: 400, headers: corsHeaders })
    }
    const args = {
      shipping_address: body.shipping_address,
      idempotency_key: idempotencyKey,
      coupon_code: body.coupon_code ?? null,
      billing_address: body.billing_address ?? body.shipping_address,
      p_delivery_method: body.delivery_method ?? 'standard',
      p_payment_method: body.payment_method ?? 'cod',
      p_bundle_id: body.bundle_id ?? null,
    }
    const { data, error } = await client.rpc('create_order', body.checkout_terms == null && body.shipping_address_id == null
      ? args
      : { ...args, p_checkout_terms: body.checkout_terms ?? null, p_shipping_address_id: body.shipping_address_id ?? null })
    if (error) return Response.json({ error: error.message, code: error.code }, {
      status: error.code === 'PT409' ? 409 : error.code === '42501' ? 403 : 400, headers: corsHeaders,
    })
    return Response.json({ order_id: data }, { status: 201, headers: { ...corsHeaders, 'Content-Type': 'application/json' } })
  } catch {
    return Response.json({ error: 'Invalid JSON request body' }, { status: 400, headers: corsHeaders })
  }
})

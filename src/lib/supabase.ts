import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import type { Database } from '../types/database.types'

export class SupabaseConfigurationError extends Error {
  constructor(message: string) {
    super(message)
    this.name = 'SupabaseConfigurationError'
  }
}

const url = import.meta.env.VITE_SUPABASE_URL?.trim()
const publishableKey = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY?.trim()

export const supabaseConfiguration = {
  url,
  isConfigured: Boolean(url && publishableKey),
}

function createSupabaseClient(): SupabaseClient<Database> | null {
  if (!url || !publishableKey) return null
  try {
    const parsed = new URL(url)
    if (parsed.protocol !== 'https:' && parsed.hostname !== 'localhost' && parsed.hostname !== '127.0.0.1') return null
  } catch {
    return null
  }
  return createClient<Database>(url, publishableKey, {
    auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true },
    global: { headers: { 'X-Client-Info': 'fact18-storefront/1.0' } },
  })
}

export const supabase = createSupabaseClient()

export function requireSupabase(): SupabaseClient<Database> {
  if (!supabase) {
    throw new SupabaseConfigurationError(
      'Supabase is not configured. Set VITE_SUPABASE_URL and VITE_SUPABASE_PUBLISHABLE_KEY in .env.local.',
    )
  }
  return supabase
}

export async function validateSupabaseConnection(): Promise<{ ok: true } | { ok: false; message: string }> {
  if (!supabase) return { ok: false, message: 'Supabase configuration is missing or invalid.' }
  const { error } = await supabase.from('website_settings').select('key').limit(1)
  if (error) return { ok: false, message: `Supabase connection failed: ${error.message}` }
  return { ok: true }
}

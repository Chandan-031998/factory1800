import { requireSupabase } from '../lib/supabase'
export const inventoryService = { async list() { const { data, error } = await requireSupabase().from('inventory').select('*').order('updated_at', { ascending: false }); if (error) throw error; return data } }

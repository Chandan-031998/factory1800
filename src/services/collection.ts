import { requireSupabase } from '../lib/supabase'
export const collectionService = { async list() { const { data, error } = await requireSupabase().from('collections').select('*').eq('status', 'published').order('created_at', { ascending: false }); if (error) throw error; return data } }

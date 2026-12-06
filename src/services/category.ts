import { requireSupabase } from '../lib/supabase'

async function activeList(table: 'fabrics' | 'occasions' | 'colours') {
  const { data, error } = await requireSupabase().from(table).select('*').eq('is_active', true).order('name')
  if (error) throw error
  return data
}

export const categoryService = {
  async list() {
    const { data, error } = await requireSupabase().from('categories').select('*').eq('is_active', true).order('sort_order')
    if (error) throw error
    return data
  },
  fabrics: () => activeList('fabrics'),
  occasions: () => activeList('occasions'),
  colours: () => activeList('colours'),
}

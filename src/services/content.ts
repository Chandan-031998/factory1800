import { requireSupabase } from '../lib/supabase'

export const contentService = {
  async banners() {
    const now=new Date().toISOString()
    const { data, error } = await requireSupabase().from('banners').select('*').eq('is_published', true)
      .or(`starts_at.is.null,starts_at.lte.${now}`).or(`ends_at.is.null,ends_at.gt.${now}`).order('sort_order').order('id')
    if (error) throw error
    return data
  },
  async navigation() {
    const { data, error } = await requireSupabase().from('navigation_menus').select('*').eq('is_published', true).order('sort_order').order('id')
    if (error) throw error
    return data
  },
  async sections() {
    const { data, error } = await requireSupabase().from('homepage_sections').select('*').eq('is_published', true).order('sort_order').order('id')
    if (error) throw error
    return data
  },
  async page(slug: string) {
    const { data, error } = await requireSupabase().from('content_pages').select('*').eq('slug', slug).eq('is_published', true).lte('published_at',new Date().toISOString()).maybeSingle()
    if (error) throw error
    return data
  },
  async faqs() {
    const { data, error } = await requireSupabase().from('faqs').select('*').eq('is_published', true).order('sort_order').order('id')
    if (error) throw error
    return data
  },
  async subscribe(email: string, source: string) {
    const normalized = email.trim().toLowerCase()
    const { error } = await requireSupabase().from('newsletter_subscribers').insert({ email: normalized, status: 'pending', consent_source: source })
    if (error && error.code !== '23505') throw error
    return { email: normalized, alreadyRegistered: error?.code === '23505' }
  },
  async contact(values: { name: string; email: string; subject?: string; message: string }) {
    const client = requireSupabase()
    const { data: authData } = await client.auth.getUser()
    const { error } = await client.from('contact_messages').insert({
      ...values,
      email: values.email.trim().toLowerCase(),
      user_id: authData.user?.id ?? null,
      status: 'new',
    })
    if (error) throw error
  },
}

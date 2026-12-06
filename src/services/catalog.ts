import { requireSupabase } from '../lib/supabase'

const productSelection = 'id,external_id,category_id,fabric_id,occasion_id,primary_colour_id,name,slug,description,care_instructions,status,is_featured,is_new,is_bestseller,seo_title,seo_description,metadata,published_at,archived_at,created_at,updated_at'

export const catalogService = {
  async listPublished(limit = 60) {
    const { data, error } = await requireSupabase().from('products').select(productSelection).eq('status', 'published').order('published_at', { ascending: false }).limit(limit)
    if (error) throw error
    return data
  },
  async getBySlug(slug: string) {
    const client = requireSupabase()
    const { data: product, error } = await client.from('products').select(productSelection).eq('slug', slug).eq('status', 'published').single()
    if (error) throw error
    const [{ data: variants, error: variantsError }, { data: images, error: imagesError }, { data: matches, error: matchesError }] = await Promise.all([
      client.from('product_variants').select('*').eq('product_id', product.id).eq('is_active', true),
      client.from('product_images').select('*').eq('product_id', product.id).order('sort_order'),
      client.from('matching_products').select('*').eq('product_id', product.id).order('sort_order'),
    ])
    if (variantsError) throw variantsError
    if (imagesError) throw imagesError
    if (matchesError) throw matchesError
    return { product, variants, images, matches }
  },
  publicImageUrl(path: string) {
    return requireSupabase().storage.from('product-images').getPublicUrl(path).data.publicUrl
  },
}

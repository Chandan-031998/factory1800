import { newRequestId } from '../lib/requestId'
import { requireSupabase } from '../lib/supabase'
import type { Database, Json } from '../types/database.types'

export type ProductStatus = Database['public']['Enums']['product_status']
export type ProductRow = Database['public']['Tables']['products']['Row']
export type ProductVariantRow = Database['public']['Tables']['product_variants']['Row']
export type ProductImageRow = Database['public']['Tables']['product_images']['Row']
export type InventoryRow = Database['public']['Tables']['inventory']['Row']

export type CatalogueOption = { id: string; name: string; slug: string; parent_id?: string | null; hex_code?: string | null }
export type CollectionOption = CatalogueOption & { status?: ProductStatus }

export type ProductEditorDetail = {
  product: ProductRow
  variants: ProductVariantRow[]
  images: ProductImageRow[]
  inventory: InventoryRow[]
  collectionIds: string[]
  matches: Array<{ product_id: string; matching_product_id: string; sort_order: number }>
}

export type VariantInput = {
  id?: string
  sku: string
  title: string
  colour_id: string | null
  size_id: string | null
  selling_price_paise: number
  original_price_paise: number | null
  weight_grams: number | null
  attributes: Json
  is_active: boolean
  quantity_on_hand: number
  reorder_level: number
}

export type ProductInput = {
  id?: string
  category_id: string
  fabric_id: string | null
  occasion_id: string | null
  primary_colour_id: string | null
  name: string
  slug: string
  description: string
  care_instructions: string | null
  status: ProductStatus
  external_id: string | null
  seo_title: string | null
  seo_description: string | null
  is_featured: boolean
  is_new: boolean
  is_bestseller: boolean
  metadata: Json
}

const IMAGE_TYPES = new Set(['image/jpeg', 'image/png', 'image/webp', 'image/avif'])
const IMAGE_LIMIT = 10 * 1024 * 1024

function fail(error: { message: string; details?: string; hint?: string; code?: string } | null) {
  if (!error) return
  const context = [error.details, error.hint].filter((value): value is string => Boolean(value)).join(' ')
  throw new Error(context ? `${error.message} ${context}` : error.message)
}

function imagePath(productId: string, file: File) {
  const extension = file.name.split('.').pop()?.toLowerCase().replace(/[^a-z0-9]/g, '') || 'jpg'
  return `${productId}/${newRequestId()}.${extension}`
}

function catalogueSlug(value: string) {
  return value.toLowerCase().trim().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '')
}

function validateImage(file: File) {
  if (!IMAGE_TYPES.has(file.type)) throw new Error(`${file.name} is not a supported image. Choose JPEG, PNG, WebP or AVIF.`)
  if (file.size > IMAGE_LIMIT) throw new Error(`${file.name} is larger than 10 MB.`)
}

export const productAdminService = {
  async resolveColour(name: string) {
    const cleanName = name.trim()
    if (!cleanName) return null
    const slug = catalogueSlug(cleanName)
    if (!slug) throw new Error('Enter a colour using letters or numbers.')
    const result = await requireSupabase()
      .from('colours')
      .upsert({ name: cleanName, slug, is_active: true }, { onConflict: 'slug' })
      .select('id')
      .single()
    fail(result.error)
    if (!result.data?.id) throw new Error(`The colour “${cleanName}” could not be saved.`)
    return result.data.id as string
  },

  async options() {
    const client = requireSupabase()
    const [categories, fabrics, occasions, colours, sizes, collections] = await Promise.all([
      client.from('categories').select('id,name,slug,parent_id').eq('is_active', true).order('sort_order'),
      client.from('fabrics').select('id,name,slug').eq('is_active', true).order('name'),
      client.from('occasions').select('id,name,slug').eq('is_active', true).order('name'),
      client.from('colours').select('id,name,slug,hex_code').eq('is_active', true).order('name'),
      client.from('sizes').select('id,name,code,sort_order').eq('is_active', true).order('sort_order'),
      client.from('collections').select('id,name,slug,status').order('name'),
    ])
    ;[categories, fabrics, occasions, colours, sizes, collections].forEach((result) => fail(result.error))
    return {
      categories: (categories.data ?? []) as CatalogueOption[],
      fabrics: (fabrics.data ?? []) as CatalogueOption[],
      occasions: (occasions.data ?? []) as CatalogueOption[],
      colours: (colours.data ?? []) as CatalogueOption[],
      sizes: (sizes.data ?? []).map((item) => ({ ...item, slug: item.code })) as CatalogueOption[],
      collections: (collections.data ?? []) as CollectionOption[],
    }
  },

  async detail(id: string): Promise<ProductEditorDetail> {
    const client = requireSupabase()
    const [product, variants, images, inventory, collections, matches] = await Promise.all([
      client.from('products').select('*').eq('id', id).single(),
      client.from('product_variants').select('*').eq('product_id', id).order('created_at'),
      client.from('product_images').select('*').eq('product_id', id).order('sort_order'),
      client.from('inventory').select('*'),
      client.from('collection_products').select('collection_id').eq('product_id', id),
      client.from('matching_products').select('*').eq('product_id', id).order('sort_order'),
    ])
    ;[product, variants, images, inventory, collections, matches].forEach((result) => fail(result.error))
    if (!product.data) throw new Error('Product not found.')
    const variantIds = new Set((variants.data ?? []).map((variant) => variant.id))
    return {
      product: product.data,
      variants: variants.data ?? [],
      images: images.data ?? [],
      inventory: (inventory.data ?? []).filter((item) => variantIds.has(item.variant_id)),
      collectionIds: (collections.data ?? []).map((item) => item.collection_id),
      matches: matches.data ?? [],
    }
  },

  async searchableProducts(excludeId?: string) {
    let request = requireSupabase()
      .from('products')
      .select('id,name,slug,status,category_id')
      .neq('status', 'archived')
      .order('name')
      .limit(300)
    if (excludeId) request = request.neq('id', excludeId)
    const { data, error } = await request
    fail(error)
    return data ?? []
  },

  async saveCore(input: ProductInput) {
    const client = requireSupabase()
    const { id, status, ...values } = input
    const timestamps = {
      published_at: status === 'published' ? new Date().toISOString() : null,
      archived_at: status === 'archived' ? new Date().toISOString() : null,
    }
    if (id) {
      const result = await client.from('products').update({ ...values, status, ...timestamps }).eq('id', id).select().single()
      fail(result.error)
      return result.data
    }

    // A previous multi-step create may have saved the draft product before a
    // variant or image failed. Resume only an exact, empty draft shell so a
    // retry does not fail forever on the unique product slug.
    const shell = await client
      .from('products')
      .select('*')
      .eq('slug', values.slug)
      .eq('name', values.name)
      .eq('status', 'draft')
      .maybeSingle()
    fail(shell.error)
    if (shell.data) {
      const [variants, images] = await Promise.all([
        client.from('product_variants').select('id', { count: 'exact', head: true }).eq('product_id', shell.data.id),
        client.from('product_images').select('id', { count: 'exact', head: true }).eq('product_id', shell.data.id),
      ])
      fail(variants.error)
      fail(images.error)
      if ((variants.count ?? 0) === 0 && (images.count ?? 0) === 0) {
        const recovered = await client
          .from('products')
          .update({ ...values, status: 'draft', published_at: null, archived_at: null })
          .eq('id', shell.data.id)
          .select()
          .single()
        fail(recovered.error)
        return recovered.data
      }
    }

    const result = await client.from('products').insert({ ...values, status: 'draft', published_at: null, archived_at: null }).select().single()
    fail(result.error)
    return result.data
  },

  async setStatus(productId: string, status: ProductStatus) {
    const { data, error } = await requireSupabase()
      .from('products')
      .update({
        status,
        published_at: status === 'published' ? new Date().toISOString() : null,
        archived_at: status === 'archived' ? new Date().toISOString() : null,
      })
      .eq('id', productId)
      .select()
      .single()
    fail(error)
    return data
  },

  async saveVariant(productId: string, input: VariantInput) {
    const client = requireSupabase()
    const { id, reorder_level } = input
    let quantity_on_hand = input.quantity_on_hand
    // Build the database payload explicitly. Product editor variants also carry
    // UI-only fields (currently `key` and `reserved`) that PostgREST rejects.
    const values = {
      sku: input.sku,
      title: input.title,
      colour_id: input.colour_id,
      size_id: input.size_id,
      selling_price_paise: input.selling_price_paise,
      original_price_paise: input.original_price_paise,
      weight_grams: input.weight_grams,
      attributes: input.attributes,
      is_active: input.is_active,
    }
    let variantId = id
    if (id) {
      const updated = await client.from('product_variants').update(values).eq('id', id).eq('product_id', productId).select().single()
      fail(updated.error)
    } else {
      const inserted = await client.from('product_variants').insert({ ...values, product_id: productId }).select().single()
      fail(inserted.error)
      variantId = inserted.data?.id
      if (!variantId) throw new Error('The variant could not be created.')
      const managed = await client.rpc('catalog_vendor_manages_stock',{variant:variantId})
      if (managed.error?.code !== 'PGRST202') fail(managed.error)
      if (managed.data) quantity_on_hand = 0
      const inventory = await client.from('inventory').insert({ variant_id: variantId, quantity_on_hand, quantity_reserved: 0, reorder_level })
      fail(inventory.error)
      if (quantity_on_hand > 0) {
        const transaction = await client.from('inventory_transactions').insert({
          variant_id: variantId,
          transaction_type: 'initial',
          quantity_delta: quantity_on_hand,
          note: 'Initial stock set during product creation',
        })
        fail(transaction.error)
      }
      return variantId
    }

    if (!variantId) throw new Error('The variant could not be saved.')
    const current = await client.from('inventory').select('*').eq('variant_id', variantId).maybeSingle()
    fail(current.error)
    if (!current.data) {
      const created = await client.from('inventory').insert({ variant_id: variantId, quantity_on_hand, quantity_reserved: 0, reorder_level })
      fail(created.error)
    } else {
      const delta = quantity_on_hand - current.data.quantity_on_hand
      const managed = delta === 0 ? null : await client.rpc('catalog_vendor_manages_stock',{variant:variantId})
      if (managed && managed.error?.code !== 'PGRST202') fail(managed.error)
      if (delta !== 0 && !managed?.data) {
        const adjusted = await client.rpc('adjust_inventory', {
          p_variant_id: variantId,
          p_delta: delta,
          p_reason: 'Product editor stock update',
          p_type: 'adjustment',
        })
        fail(adjusted.error)
      }
      const threshold = await client.from('inventory').update({ reorder_level }).eq('variant_id', variantId)
      fail(threshold.error)
    }
    return variantId
  },

  async discardDraftShell(productId: string) {
    const result = await requireSupabase().from('products').delete().eq('id', productId).eq('status', 'draft')
    fail(result.error)
  },

  async deactivateVariants(productId: string, activeIds: string[]) {
    const client = requireSupabase()
    const current = await client.from('product_variants').select('id').eq('product_id', productId).eq('is_active', true)
    fail(current.error)
    const removed = (current.data ?? []).map((item) => item.id).filter((id) => !activeIds.includes(id))
    if (!removed.length) return
    const result = await client.from('product_variants').update({ is_active: false }).in('id', removed)
    fail(result.error)
  },

  async syncCollections(productId: string, collectionIds: string[]) {
    const client = requireSupabase()
    const removed = await client.from('collection_products').delete().eq('product_id', productId)
    fail(removed.error)
    if (!collectionIds.length) return
    const inserted = await client.from('collection_products').insert(collectionIds.map((collection_id, sort_order) => ({ collection_id, product_id: productId, sort_order })))
    fail(inserted.error)
  },

  async syncMatches(productId: string, matchingIds: string[]) {
    const client = requireSupabase()
    const removed = await client.from('matching_products').delete().eq('product_id', productId)
    fail(removed.error)
    if (!matchingIds.length) return
    const inserted = await client.from('matching_products').insert(matchingIds.map((matching_product_id, sort_order) => ({ product_id: productId, matching_product_id, sort_order })))
    fail(inserted.error)
  },

  async uploadImages(productId: string, selections: Array<File | { file: File; altText?: string }>, onProgress?: (complete: number, total: number) => void) {
    const client = requireSupabase()
    const existing = await client.from('product_images').select('sort_order,is_primary').eq('product_id', productId).order('sort_order', { ascending: false }).limit(1)
    fail(existing.error)
    let order = (existing.data?.[0]?.sort_order ?? -1) + 1
    let complete = 0
    for (const selection of selections) {
      const file = selection instanceof File ? selection : selection.file
      validateImage(file)
      const path = imagePath(productId, file)
      const upload = await client.storage.from('product-images').upload(path, file, { cacheControl: '3600' })
      fail(upload.error)
      const inserted = await client.from('product_images').insert({
        product_id: productId,
        storage_path: path,
        alt_text: (selection instanceof File ? '' : selection.altText?.trim()) || file.name.replace(/\.[^.]+$/, '').replace(/[-_]+/g, ' '),
        sort_order: order,
        is_primary: order === 0,
      })
      if (inserted.error) {
        await client.storage.from('product-images').remove([path])
        fail(inserted.error)
      }
      order += 1
      complete += 1
      onProgress?.(complete, selections.length)
    }
  },

  async updateImage(id: string, values: { alt_text?: string; sort_order?: number; variant_id?: string | null }) {
    const { error } = await requireSupabase().from('product_images').update(values).eq('id', id)
    fail(error)
  },

  async setPrimaryImage(productId: string, imageId: string) {
    const client = requireSupabase()
    const cleared = await client.from('product_images').update({ is_primary: false }).eq('product_id', productId)
    fail(cleared.error)
    const selected = await client.from('product_images').update({ is_primary: true }).eq('id', imageId).eq('product_id', productId)
    fail(selected.error)
  },

  async reorderImages(images: Array<{ id: string; sort_order: number }>) {
    for (const image of images) {
      const { error } = await requireSupabase().from('product_images').update({ sort_order: image.sort_order }).eq('id', image.id)
      fail(error)
    }
  },

  async replaceImage(image: ProductImageRow, file: File) {
    validateImage(file)
    const client = requireSupabase()
    const path = imagePath(image.product_id, file)
    const upload = await client.storage.from('product-images').upload(path, file, { cacheControl: '3600' })
    fail(upload.error)
    const updated = await client.from('product_images').update({ storage_path: path }).eq('id', image.id)
    if (updated.error) {
      await client.storage.from('product-images').remove([path])
      fail(updated.error)
    }
    await this.removeStoragePathIfUnused(image.storage_path)
  },

  async removeImage(image: ProductImageRow) {
    const client = requireSupabase()
    const removed = await client.from('product_images').delete().eq('id', image.id).eq('product_id', image.product_id)
    fail(removed.error)
    await this.removeStoragePathIfUnused(image.storage_path)
    const remaining = await client.from('product_images').select('id,is_primary').eq('product_id', image.product_id).order('sort_order').limit(1)
    fail(remaining.error)
    if (image.is_primary && remaining.data?.[0]) await this.setPrimaryImage(image.product_id, remaining.data[0].id)
  },

  async removeStoragePathIfUnused(path: string) {
    if (!path || /^(https?:|blob:|data:)/i.test(path)) return
    const client = requireSupabase()
    const used = await client.from('product_images').select('id', { count: 'exact', head: true }).eq('storage_path', path)
    fail(used.error)
    if ((used.count ?? 0) > 0) return
    const removed = await client.storage.from('product-images').remove([path])
    fail(removed.error)
  },
}

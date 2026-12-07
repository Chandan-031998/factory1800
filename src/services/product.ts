import { requireSupabase } from '../lib/supabase'
import type { Product } from '../types'

type CatalogVariant = { id: string; sku: string; title: string | null; price: number; originalPrice: number | null; size: string | null; colour: string | null; colourHex: string | null; available: boolean }
type CatalogRecord = { id: string; externalId: string; slug: string; name: string; category: Product['category']; subcategory: string; fabric: string; occasion: string; colour: string; description: string; care: string; price: number; originalPrice: number | null; isNew: boolean; isBestseller: boolean; collection: string; images: { path: string; alt: string }[]; variants: CatalogVariant[]; matchingIds: string[] }
type CatalogResponse = { total: number; page: number; pageSize: number; items: CatalogRecord[] }

export type ProductSearch = {
  page?: number; pageSize?: number; query?: string; category?: string; fabric?: string; occasion?: string
  colour?: string; collection?: string; subcategory?: string; maxPrice?: number; newOnly?: boolean
  bestsellersOnly?: boolean; sort?: string; slug?: string; ids?: string[]
}

function imageUrl(path?: string) {
  if (!path) return '/images/product-1.jpg'
  if (path.startsWith('demo/')) return `/images/${path.slice(5)}`
  if (path.startsWith('/')) return path
  return requireSupabase().storage.from('product-images').getPublicUrl(path).data.publicUrl
}

function mapProduct(record: CatalogRecord): Product {
  const variants = record.variants ?? []
  const selected = variants.find((variant) => variant.available) ?? variants[0]
  const images = record.images ?? []
  const colours = [...new Set(variants.map((variant) => variant.colourHex).filter((value): value is string => Boolean(value)))]
  return {
    id: record.id, externalId: record.externalId, variantId: selected?.id ?? '', slug: record.slug, name: record.name,
    category: record.category, subcategory: record.subcategory, collection: record.collection, fabric: record.fabric,
    occasion: record.occasion, colour: selected?.colour ?? record.colour, colours,
    sizes: variants.map((variant) => variant.size).filter((value): value is string => Boolean(value)),
    originalPrice: record.originalPrice ? record.originalPrice / 100 : undefined, price: record.price / 100,
    image: imageUrl(images[0]?.path), alternateImage: imageUrl(images[1]?.path ?? images[0]?.path), images: images.map((image) => imageUrl(image.path)),
    description: record.description, care: record.care, available: variants.some((variant) => variant.available),
    isNew: record.isNew, isBestseller: record.isBestseller, matchingIds: record.matchingIds ?? [],
    variants:variants.map((variant)=>({...variant,price:variant.price/100,originalPrice:variant.originalPrice?variant.originalPrice/100:undefined})),
  }
}

export const productService = {
  async search(options: ProductSearch = {}) {
    const { data, error } = await requireSupabase().rpc('search_catalog', {
      p_page: options.page ?? 1, p_page_size: options.pageSize ?? 24, p_query: options.query ?? null,
      p_category: options.category ?? null, p_fabric: options.fabric ?? null, p_occasion: options.occasion ?? null,
      p_colour: options.colour ?? null, p_collection: options.collection ?? null, p_subcategory: options.subcategory ?? null,
      p_max_price_paise: options.maxPrice ? options.maxPrice * 100 : null, p_new_only: options.newOnly ?? false,
      p_bestsellers_only: options.bestsellersOnly ?? false, p_sort: options.sort ?? 'recommended',
      p_slug: options.slug ?? null, p_ids: options.ids ?? null,
    })
    if (error) throw error
    const response = data as unknown as CatalogResponse
    return { ...response, items: (response.items ?? []).map(mapProduct) }
  },
  async getBySlug(slug: string) {
    const result = await this.search({ slug, pageSize: 1 })
    if (!result.items[0]) throw new Error('This product is no longer available.')
    return result.items[0]
  },
  async getByIds(ids: string[]) {
    if (!ids.length) return []
    return (await this.search({ ids, pageSize: Math.min(ids.length, 60) })).items
  },
  publicImageUrl: imageUrl,
}

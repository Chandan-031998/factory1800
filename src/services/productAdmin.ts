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
  const extension = file.type==='image/jpeg'?'jpg':file.type.split('/')[1]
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

  async saveEditor(
    target: string, product: ProductInput, version: string|null,
    variants: Array<VariantInput & {expected_quantity:number|null}>,
    collections: string[], matches: string[], existingImages: ProductImageRow[],
    pending: Array<{file:File;altText:string}>,
    onProgress?: (complete:number,total:number)=>void,
  ) {
    const client=requireSupabase()
    const bucket=client.storage.from('product-images')
    const staged:Array<{storage_path:string;alt_text:string;sort_order:number}>=[]
    let safeToRemove=true
    // Validate the entire batch before making its first storage write.
    pending.forEach(({file})=>validateImage(file))
    try {
      for (const [index,{file,altText}] of pending.entries()) {
        const path=imagePath(target,file)
        staged.push({storage_path:path,alt_text:altText.trim()||file.name,sort_order:existingImages.length+index})
        const upload=await bucket.upload(path,file,{cacheControl:'3600'})
        fail(upload.error)
        onProgress?.(index+1,pending.length)
      }
      safeToRemove=false
      const {data,error}=await client.rpc('save_catalogue_product',{target,body:{
        product,version,variants,collections,matches,
        images:[...existingImages.map((image,sort_order)=>({id:image.id,alt_text:image.alt_text.trim(),variant_id:image.variant_id,sort_order})),...staged],
      }})
      if(error&&/^[0-9A-Z]{5}$/.test(error.code??''))safeToRemove=true
      fail(error)
      if(!data) throw new Error('Product save could not be confirmed.')
      return data
    } catch (failure) {
      if (safeToRemove&&staged.length) {
        // A lost RPC response leaves uploads in place because the database transaction may still commit.
        await bucket.remove(staged.map(image=>image.storage_path)).catch(()=>undefined)
      }
      throw failure
    }
  },

  async setPrimaryImage(productId:string,imageId:string) {
    const {error}=await requireSupabase().rpc('set_catalogue_primary_image',{target:productId,image:imageId})
    fail(error)
  },

  async replaceImage(image: ProductImageRow, file: File) {
    validateImage(file)
    const client = requireSupabase()
    const path = imagePath(image.product_id, file)
    const upload = await client.storage.from('product-images').upload(path, file, { cacheControl: '3600' })
    fail(upload.error)
    const updated=await client.rpc('manage_catalogue_image',{target:image.product_id,image:image.id,replacement:path})
    if(updated.error){
      if(/^[0-9A-Z]{5}$/.test(updated.error.code??''))await client.storage.from('product-images').remove([path])
      fail(updated.error)
    }
  },

  async removeImage(image:ProductImageRow) {
    const {error}=await requireSupabase().rpc('manage_catalogue_image',{target:image.product_id,image:image.id})
    fail(error)
  },
}

import { requireSupabase } from '../lib/supabase'
import { vendorQueryKey, type ProductDetail } from './vendorAdmin'

export const datasetKey = [...vendorQueryKey, 'datasets'] as const
export const previewLifetime = 60
export const previewFreshTime = 45_000

export const reviewActions = {
  start: 'Start review',
  approve: 'Approve dataset',
  reject: 'Reject dataset',
  corrections: 'Request corrections',
  deactivate: 'Mark inactive',
  archive: 'Archive submission',
} as const

export const correctionLabels = {
  images: 'Additional images',
  specifications: 'Missing specifications',
  price: 'Supply price clarification',
  variants: 'Variant corrections',
} as const

export type ReviewAction = keyof typeof reviewActions
export type CorrectionTopic = keyof typeof correctionLabels
export type MediaState = 'available' | 'legacy_unlinked' | 'no_media' | 'no_image' | 'unavailable'

export const mediaStateText: Record<MediaState, string> = {
  available: 'Preview unavailable',
  legacy_unlinked: 'Legacy image has no linked original',
  no_media: 'No original media submitted',
  no_image: 'No image submitted',
  unavailable: 'Linked file unavailable in private storage',
}

export const canRequestCorrections = (status: string) => ['submitted', 'under_review'].includes(status)

export type DatasetRow = {
  id: string
  vendor_id: string
  store_name: string
  name: string
  category_name: string | null
  subcategory_name: string | null
  sku: string
  vendor_price: number | null
  available_quantity: number
  approval_status: string
  corrections_requested: boolean
  submitted_at: string | null
  updated_at: string
  variants: { total: number; in_stock: number; available_units: number }
  media: {
    image_count: number
    linked_count: number
    available_images: number
    available_count: number
    thumbnail_id: string | null
    state: MediaState
  }
}

export type DatasetHistory = {
  id: number
  event: string
  occurred_at: string
  actor_id: string | null
  from_status: string | null
  to_status: string
  note: string | null
  correction_topics: CorrectionTopic[]
}

export type DatasetDetail = ProductDetail & {
  media_state: MediaState
  parent_category: string | null
  history: DatasetHistory[]
}

export type DatasetMedia = {
  id: string
  primary: boolean
  label: string
  available: boolean
  type: string | null
  filename: string | null
  size: string | null
  width: string | null
  height: string | null
  unavailable_reason: 'invalid_path' | 'bucket_unconfigured' | 'private_object_unavailable' | null
}

type MediaLocation = { id: string; bucket: string; path: string }
type Selector = { id: string; name: string }
type ListFilters = { q: string; supplier: string | null; category: string | null; review_status: string | null; stock: string | null; images: string | null; page_number: number }

function result<T>(response: { data: unknown; error: { message: string; code?: string } | null }): T {
  if (response.error?.code === 'PGRST202') {
    throw new Error('The dataset backend is unavailable. Apply the Phase 1 migration in the development environment.')
  }
  if (response.error) throw new Error(response.error.message)
  return response.data as T
}

export const vendorDatasets = {
  async list(filters: ListFilters) {
    return result<{ rows: DatasetRow[]; count: number; vendors: Selector[]; categories: Selector[] }>(
      await requireSupabase().rpc('admin_vendor_dataset_list', filters),
    )
  },
  async detail(target: string) {
    return result<DatasetDetail>(await requireSupabase().rpc('admin_vendor_dataset_detail', { target }))
  },
  async gallery(target: string) {
    return result<DatasetMedia[]>(await requireSupabase().rpc('admin_vendor_dataset_gallery', { target }))
  },
  async locations(media_ids: string[]) {
    if (media_ids.length === 0) return []
    return result<MediaLocation[]>(await requireSupabase().rpc('admin_vendor_dataset_media_locations', { media_ids }))
  },
  async previews(mediaIds: string[]) {
    const locations = await vendorDatasets.locations(mediaIds)
    const buckets = new Map<string, MediaLocation[]>()
    for (const location of locations) {
      const files = buckets.get(location.bucket) ?? []
      files.push(location)
      buckets.set(location.bucket, files)
    }
    const urls = await Promise.all(Array.from(buckets, async ([bucket, files]) => {
      const paths = [...new Set(files.map(file => file.path))]
      const { data, error } = await requireSupabase().storage.from(bucket).createSignedUrls(paths, previewLifetime)
      if (error) return []
      const byPath = new Map(data.filter(item => item.path && item.signedUrl && !item.error).map(item => [item.path, item.signedUrl]))
      return files.flatMap(file => {
        const url = byPath.get(file.path)
        return url ? [[file.id, url] as const] : []
      })
    }))
    return Object.fromEntries(urls.flat())
  },
  async original(location: MediaLocation) {
    const { data, error } = await requireSupabase().storage.from(location.bucket).download(location.path, {}, { cache: 'no-store' })
    if (error) throw new Error('The original file is unavailable or access has changed.')
    return data
  },
  async review(target: string, operation: ReviewAction, note: string, correction_topics: CorrectionTopic[], expected_updated_at: string) {
    result(await requireSupabase().rpc('admin_review_vendor_dataset', {
      target, operation, note, correction_topics, expected_updated_at,
    }))
  },
}

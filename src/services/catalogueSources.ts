import { requireSupabase } from '../lib/supabase'
import type { DatasetMedia } from './vendorDatasets'

export type CatalogueSource = {
  id: string
  product_id: string
  product_name: string
  submission_id: string
  submission_name: string
  submission_sku: string
  dataset_event_id: string
  vendor_name: string
  media_ids: string[]
  linked_at: string
  approved_at: string
  ended_at: string | null
  revision_reason: string | null
  current_assignment: { id: string; vendor_name: string; confirmed_at: string | null } | null
}

type SourceOptions = { event_id: string; approved_at: string; media: DatasetMedia[] }

export const catalogueSourceKey = ['admin', 'catalogue-sources'] as const

function result<T>({ data, error }: { data: unknown; error: { message: string; code?: string } | null }): T {
  if (error?.code === 'PGRST202') throw new Error('Source linking requires the Phase 2 catalogue migration on this backend.')
  if (error) throw new Error(error.message)
  return data as T
}

export const catalogueSources = {
  async history(scope: { product?: string; submission?: string }) {
    return result<CatalogueSource[]>(await requireSupabase().rpc('admin_catalogue_sources', scope))
  },
  async options(submission: string) {
    return result<SourceOptions | null>(await requireSupabase().rpc('admin_catalogue_source_options', { submission }))
  },
  async searchProducts(search: string) {
    return result<{ id: string; name: string; status: string }[]>(await requireSupabase()
      .from('products').select('id,name,status').neq('status', 'archived')
      .ilike('name', `%${search.trim()}%`).order('name').order('id').limit(25))
  },
  async link(input: { product: string; submission: string; approved_event: string; selected_media: string[]; expected_source: string | null; reason?: string }) {
    return result<string>(await requireSupabase().rpc('admin_link_catalogue_source', input))
  },
}

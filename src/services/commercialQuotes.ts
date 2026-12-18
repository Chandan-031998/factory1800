import { requireSupabase } from '../lib/supabase'
import type { Database, Json } from '../types/database.types'

type Party = 'admin' | 'vendor'
export type CommercialLine = {
  id: string
  catalogue_id: string | null
  submission_id: string | null
  variant_id: string | null
  snapshot_name: string
  sku: string
  variant_name: string | null
  unit_price_paise: number
  reference_quantity: number
  preparation_days: number
  customization: boolean
  notes: string
  total_paise: number
}
export type CommercialVersion = {
  id: string
  number: number | null
  base_version: string | null
  author_party: Party
  subject: string
  quote_date: string
  valid_until: string
  terms: string
  shared_notes: string
  tax_terms: string
  vendor_business: string
  internal_note?: string
  sent_at: string | null
  lines: CommercialLine[]
  total_paise: number
}
export type CommercialDetail = {
  id: string
  vendor_id: string
  vendor_name: string
  supplier_operational: boolean
  offer_eligible: boolean
  reference: string
  revision: number
  state: string
  initiator: Party
  latest_author: Party | null
  latest_version: string | null
  accepted_version: string | null
  response_party: Party | null
  versions: CommercialVersion[]
  events: { id: number; version_id: string; action: string; actor_party: Party; reason: string | null; created_at: string }[]
  applications: { line_id: string; assignment_id: string; product_id: string; applied_at: string }[]
}
type ProductChoice = {
  id: string
  kind: 'catalogue' | 'dataset'
  name: string
  sku: string
  suggested_paise: number | null
  variants: { id: string; sku: string; name: string }[]
}
type Row = Pick<CommercialDetail, 'id' | 'vendor_id' | 'vendor_name' | 'reference' | 'state' | 'initiator' | 'latest_author'> &
  { subject: string | null; activity: string; quote_date: string | null }
type ApplyContext = {
  version_id: string
  vendor_id: string
  unit_price_paise: number
  preparation_days: number
  customization: boolean
  variant_specific: boolean
  products: { id: string; name: string; has_variant_terms: boolean; current_assignment: {
    id: string; vendor_name: string; price_paise: number; preparation_days: number; customization: boolean; confirmed_at: string | null
    proposed_price_paise: number | null
  } | null }[]
}
type Filters = Omit<Database['public']['Functions']['commercial_quote_list']['Args'], 'side'>
export type QuoteCommand = { target: string | null; supplier: string; action: string; expected_revision: number; expected_version: string | null; body: Json }

function result<T>(response: { data: unknown; error: { message: string; code?: string } | null }): T {
  if (response.error?.code === 'PGRST202') throw new Error('Commercial quotations require migration 051 on this backend.')
  if (response.error) throw new Error(response.error.message)
  return response.data as T
}

export const commercialQuoteKey = ['admin', 'commercial-quotes'] as const
export const commercialQuotes = {
  async list(filters: Filters) {
    return result<{ rows: Row[]; count: number; counts: Record<string, number> }>(
      await requireSupabase().rpc('commercial_quote_list', { ...filters, side: 'admin' }),
    )
  },
  async detail(target: string) {
    return result<CommercialDetail>(await requireSupabase().rpc('commercial_quote_detail', { target, side: 'admin' }))
  },
  async products(supplier: string, search: string) {
    return result<ProductChoice[]>(await requireSupabase().rpc('commercial_quote_products', { supplier, search, side: 'admin' }))
  },
  async command(input: QuoteCommand, request_id: string) {
    return result<{ id: string; reference: string; assignment_id: string | null }>(
      await requireSupabase().rpc('commercial_quote_command', { ...input, request_id, side: 'admin' }),
    )
  },
  async application(target: string, line_id: string) {
    return result<ApplyContext>(await requireSupabase().rpc('commercial_quote_review_context', { target, line_id }))
  },
}

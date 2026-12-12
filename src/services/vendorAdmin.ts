import { requireSupabase } from '../lib/supabase'
import type { Database, Json } from '../types/database.types'

export const vendorStatusLabels = {
  draft: 'Draft',
  pending_verification: 'Pending Verification',
  under_review: 'Under Review',
  approved: 'Approved',
  rejected: 'Rejected',
  suspended: 'Suspended',
} as const

export type VendorStatus = keyof typeof vendorStatusLabels
export type VendorAction = 'start' | 'approve' | 'corrections' | 'reject' | 'suspend' | 'reactivate'
export type EvidenceAction = 'approve_category' | 'request_category_corrections' | 'verify_document' | 'reject_document' | 'replace_document'
export type EvidenceType = 'documents' | 'categories'
type MoneyTotal = { currency: string; amount: number }

type VendorAccount = {
  id: string
  store_name: string
  business_name: string
  owner_name: string | null
  business_type: string | null
  business_email: string | null
  business_phone: string | null
  business_description: string | null
  website_url: string | null
  year_established: number | null
  logo_url: string | null
  created_at: string
  submitted_at: string | null
  onboarding_completed: boolean
  onboarding_step: number
  status: VendorStatus
}

export type VendorListRow = VendorAccount & {
  categories: string[]
  document_count: number
  products: number
  orders: number
  earnings: MoneyTotal[]
  requirements: string[] | null
}

type ReviewedDocument = {
  id: string
  document_type: string
  status: 'pending' | 'verified' | 'rejected'
  filename: string
  created_at: string
  reviewed_by: string | null
  reviewed_at: string | null
  review_note: string | null
  preview_available: boolean
}

export type VendorProfile = {
  account: VendorAccount & { reviewed_at: string | null; approved_at: string | null; verification_remarks: string | null }
  requirements: string[]
  categories: { id: string; name: string; is_active: boolean; approved_at: string | null }[]
  addresses: { id: string; address_type: string; address_line1: string; address_line2: string | null; city: string; state: string | null; postal_code: string; country: string }[]
  documents: ReviewedDocument[]
  bank_accounts: { id: string; account_holder_name: string; bank_name: string; branch: string | null; account_on_file: boolean }[]
  agreements: { id: string; agreement_version: string; accepted_at: string }[]
  activity: { id: number; action: string; note: string | null; actor_id: string | null; created_at: string }[]
}

export type CategoryVerification = {
  categories: {
    id: string
    name: string
    approved_at: string | null
    review_note: string | null
    corrections_requested_at: string | null
    can_review: boolean
    blockers: string[]
    documents: {
      document_type: string
      expiry_required: boolean
      document_id: string | null
      filename: string | null
      expires_on: string | null
      state: 'missing' | 'rejected' | 'expired' | 'unverified' | 'expiry_required' | 'unavailable' | 'verified'
    }[]
  }[]
  documents: Record<string, { expires_on: string | null; expired: boolean; expiry_required: boolean; can_review: boolean }>
}

type ListArgs = Database['public']['Functions']['admin_vendor_list']['Args']

export const vendorQueryKey = ['admin', 'vendors'] as const
export const vendorQueueCountQuery = {
  queryKey: [...vendorQueryKey, 'queue-count'],
  staleTime: 30_000,
  refetchInterval: 60_000,
  retry: false,
  queryFn: async () => {
    const { data, error } = await requireSupabase().rpc('admin_vendor_queue_count')
    if (error) throw new Error(error.message)
    return data
  },
} as const

export const vendorAdmin = {
  async overview(from: string, to: string) {
    const { data, error } = await requireSupabase().rpc('admin_vendor_overview', { from_date: from, to_date: to })
    if (error) throw new Error(error.message)
    return data as unknown as {
      statuses: Partial<Record<VendorStatus, number>>
      pending: number
      products: number
      pending_products: number
      orders: number
      pending_settlements: number
      disputed_settlements: number
      open_returns: number
      sales: MoneyTotal[]
      commission: MoneyTotal[]
      recent_activity: { id: number; created_at: string; action: string; vendor_id: string | null }[]
      recent_submissions: { id: string; name: string; status: string; submitted_at: string }[]
      top_stores: (MoneyTotal & { id: string; store_name: string })[]
      registrations: { day: string; total: number }[]
      category_counts: { name: string; total: number }[]
      recent: Pick<VendorAccount, 'id' | 'store_name' | 'status' | 'created_at'>[]
    }
  },

  async list(args: ListArgs) {
    const { data, error } = await requireSupabase().rpc('admin_vendor_list', args)
    if (error) throw new Error(error.message)
    return data as unknown as { rows: VendorListRow[]; count: number; business_types: string[] }
  },

  async categories() {
    const { data, error } = await requireSupabase().from('categories').select('id,name').order('name')
    if (error) throw new Error(error.message)
    return data ?? []
  },

  async profile(id: string) {
    const { data, error } = await requireSupabase().rpc('admin_vendor_profile', { target: id })
    if (error) throw new Error(error.message)
    return data as unknown as VendorProfile
  },

  async evidence(type: EvidenceType, page: number) {
    const { data, error } = await requireSupabase().rpc('admin_vendor_evidence_queue', {
      evidence_type: type, page_number: page, page_size: 25,
    })
    if (error) throw new Error(error.message)
    return data as unknown as { count: number; rows: {
      vendor_id: string; store_name: string; evidence_id: string; label: string; status: string
      filename: string | null; created_at: string | null; reviewed_at: string | null; reviewed_by: string | null
    }[] }
  },

  async review(id: string, operation: VendorAction, note: string, attest: boolean) {
    const { error } = await requireSupabase().rpc('admin_review_vendor', { target: id, operation, note, attest })
    if (error) throw new Error(error.message)
  },

  async categoryVerification(id: string) {
    const { data, error } = await requireSupabase().rpc('admin_vendor_category_verification', { target: id })
    if (error) throw new Error(error.message)
    return data as unknown as CategoryVerification
  },

  async reviewEvidence(id: string, evidence: string, operation: EvidenceAction, note: string, expiresOn: string | null) {
    const { error } = await requireSupabase().rpc('admin_review_vendor_evidence_dated', {
      target: id, evidence, operation, note, valid_until: expiresOn,
    })
    if (error) throw new Error(error.message)
  },

  async document(evidence: string, download = false) {
    const client = requireSupabase()
    const { data, error } = await client.rpc('admin_vendor_document_location', { evidence })
    if (error) throw new Error(error.message)
    const { bucket, path, type } = data as { bucket: string; path: string; type: string | null }
    const signed = await client.storage.from(bucket).createSignedUrl(path, 60, { download })
    if (signed.error) throw new Error(signed.error.message)
    return { url: signed.data.signedUrl, type }
  },
}

export type OperationalRow = Record<string, string | number | boolean | null> & {
  id: string
  vendor_id: string | null
  store_name: string | null
  currency?: string
}
export type ProductDetail = {
  product: OperationalRow
  attributes: { key: string; label: string; value: unknown; unit: string | null }[]
  variants: (OperationalRow & { attribute_values: unknown })[]
  media_count: number
  stock_history: OperationalRow[]
}
export type OrderDetail = { order: OperationalRow; items: OperationalRow[]; history: OperationalRow[]; shipments: OperationalRow[] }
export type SupportThread = {
  ticket: OperationalRow & {
    subject: string
    description: string
    status: string
    priority: string
  }
  messages: { id: string; author_id: string; body: string; created_at: string; has_attachment: boolean }[]
}

export const vendorOperations = {
  async list(resource: string, vendor: string | null, search: string, page: number, size = 25) {
    const { data, error } = await requireSupabase().rpc('admin_vendor_operational_list', {
      resource, target: vendor, q: search, page_number: page, page_size: size,
    })
    if (error) throw new Error(error.message)
    return data as unknown as { count: number; rows: OperationalRow[] }
  },
  async product(id: string) {
    const { data, error } = await requireSupabase().rpc('admin_vendor_product_detail', { target: id })
    if (error) throw new Error(error.message)
    return data as unknown as ProductDetail
  },
  async order(id: string) {
    const { data, error } = await requireSupabase().rpc('admin_vendor_order_detail', { target: id })
    if (error) throw new Error(error.message)
    return data as unknown as OrderDetail
  },
  async thread(id: string) {
    const { data, error } = await requireSupabase().rpc('admin_vendor_support_thread', { target: id })
    if (error) throw new Error(error.message)
    return data as unknown as SupportThread
  },
  async updateSupport(id: string, body: string, priority: string, status: string) {
    const { error } = await requireSupabase().rpc('admin_update_vendor_support', { target: id, body, priority, state: status })
    if (error) throw new Error(error.message)
  },
}

export const productReviewActions = {
  start: 'Start review',
  approve: 'Approve submission',
  reject: 'Reject submission',
  corrections: 'Request changes',
  deactivate: 'Mark inactive',
  archive: 'Archive submission',
} as const
export type ProductReviewAction = keyof typeof productReviewActions
export type ProductReviewMedia = { id: string; label: string; type: string; primary: boolean }

export async function vendorProductMedia(id: string) {
  const { data, error } = await requireSupabase().rpc('admin_vendor_product_media', { target: id })
  if (error) throw new Error(error.message)
  return data as unknown as ProductReviewMedia[]
}

export async function signVendorProductMedia(id: string, evidence: string) {
  const client = requireSupabase()
  const { data, error } = await client.rpc('admin_vendor_product_media', { target: id, evidence })
  if (error) throw new Error(error.message)
  const { bucket, path, type } = data as { bucket: string; path: string; type: string }
  const signed = await client.storage.from(bucket).createSignedUrl(path,60)
  if (signed.error) throw new Error(signed.error.message)
  return { url: signed.data.signedUrl, type }
}

export async function reviewVendorProduct(id: string, action: ProductReviewAction, note: string, price: number | null) {
  const { error } = await requireSupabase().rpc('admin_review_vendor_product', {
    target: id, operation: action, note, price_paise: price,
  })
  if (error) throw new Error(error.message)
}

export async function vendorStorageSettings() {
  const { data, error } = await requireSupabase().rpc('admin_vendor_storage_settings')
  if (error) throw new Error(error.message)
  return data as { documents: string | null; media: string | null; private_buckets: string[] }
}

export async function updateVendorStorage(documents: string, media: string) {
  const { error } = await requireSupabase().rpc('admin_set_vendor_storage', { documents: documents || null, media: media || null })
  if (error) throw new Error(error.message)
}

export type CategoryAttribute = {
  id: string
  name: string
  attribute_key: string
  input_type: string
  group_id: string | null
  unit: string | null
  display_order: number
  is_required: boolean
  is_filterable: boolean
  is_searchable: boolean
  is_variant_attribute: boolean
  is_active: boolean
  validation_rules: Json
  options: { value: string; label: string }[]
}

export async function vendorCategoryAttributes(category: string) {
  const { data, error } = await requireSupabase().rpc('admin_vendor_category_attributes', { category })
  if (error) throw new Error(error.message)
  return data as unknown as { attributes: CategoryAttribute[]; groups: { id: string; name: string }[] }
}

export async function saveVendorCategoryAttribute(category: string, id: string | null, definition: Json, choices: Json) {
  const { error } = await requireSupabase().rpc('admin_save_vendor_category_attribute', {
    category, attribute: id, definition, choices,
  })
  if (error) throw new Error(error.message)
}

export async function adjustVendorInventory(target: string, delta: number, reason: string) {
  const { error } = await requireSupabase().rpc('admin_adjust_vendor_inventory', { target, delta, reason })
  if (error) throw new Error(error.message)
}

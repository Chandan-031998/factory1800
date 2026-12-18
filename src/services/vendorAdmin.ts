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

export type ReviewedDocument = {
  id: string
  document_type: string
  status: 'pending' | 'verified' | 'rejected'
  filename: string
  created_at: string
  reviewed_by: string | null
  reviewed_at: string | null
  review_note: string | null
  preview_available: boolean
  mime_type?: string | null
  size_bytes?: string | null
  expires_on?: string | null
  expiry_required?: boolean
  category_request_id?: string | null
  request_reference?: string | null
  replaces_document_id?: string | null
  replaced_by?: string | null
  history?: { action: string; date: string; status: string | null; note: string | null }[]
}

export type VendorProfile = {
  account: VendorAccount & { reviewed_at: string | null; approved_at: string | null; verification_remarks: string | null; banner_url: string | null }
  requirements: string[]
  categories: { id: string; name: string; is_active: boolean; approved_at: string | null }[]
  addresses: {
    id: string; address_type: string; address_line1: string; address_line2: string | null; city: string
    state: string | null; postal_code: string; country: string; landmark: string | null
    contact_name: string | null; contact_number: string | null
  }[]
  documents: ReviewedDocument[]
  bank_accounts: {
    id: string; account_holder_name: string; bank_name: string; branch: string | null; account_on_file: boolean
    status?: 'pending' | 'verified' | 'rejected' | null; masked_account_number?: string | null
  }[]
  memberships?: { user_id: string; role: 'owner' | 'member'; created_at: string; is_account_creator: boolean }[] | null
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

type DashboardActivity = {
  kind: 'dataset' | 'quotation' | 'category' | 'invoice' | 'assignment' | 'assignment_notice' | 'order' | 'settlement' | 'support' | 'account'
  key: string
  action: string
  target: string
  occurred_at: string
}

export type VendorDashboard = {
  as_of: string
  start_day: string
  end_day: string
  current: {
    vendor_statuses: Partial<Record<VendorStatus, number>>
    approval_queue: { pending_verification: number; under_review: number }
    datasets: { submitted: number; under_review: number }
    assignments: { active: number; pending_confirmation: number; price_proposals: number; unavailable_variants: number }
    fulfilments: { new: number; preparing: number; ready_for_pickup: number }
    shipping: { scheduled: number; collected_for_inspection: number; in_transit: number }
    open_returns: number
    released_studio_work: number
    category_review: number
    quote_admin_response: number
    quote_vendor_response: number
    invoice_review: number
    support_open: number
    settlement_pending: number
    settlement_disputed: number
  }
  period: {
    registrations: number
    fulfilments_created: number
    deliveries_completed: number
    returns_opened: number
    retail_receipts_paise: string
    supplier_line_value_paise: string | null
    recorded_earnings_paise: string
    authorized_adjustments_paise: string
    approved_invoice_claims_paise: string
    payment_confirmations: number
    payments_recorded_paise: string | null
  }
  settlements: {
    eligible_paise: string
    awaiting_paise: string
    processing_paise: string
    confirmed_paise: string
    outstanding_paise: string
    disputed_paise: string
    deductions_paise: string
    payable_paise: string
    historical_confirmations: number
  }
  registrations_by_day: { day: string; total: number }[]
  activity: DashboardActivity[]
}

export const vendorAdmin = {
  async overview(from: string, to: string) {
    const { data, error } = await requireSupabase().rpc('admin_vendor_dashboard', { start_day: from, end_day: to })
    if (error) throw new Error(error.message)
    if (!data) throw new Error('Vendor dashboard unavailable.')
    return data as unknown as VendorDashboard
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
    const { data, error } = await requireSupabase().functions.invoke<{ signed_url: string; mime_type: string }>(
      'vendor-verification-document', { body: { evidence_id: evidence, side: 'admin', download } },
    )
    if (error) throw new Error(error.message)
    if (!data?.signed_url) throw new Error('Document unavailable')
    return { url: data.signed_url, type: data.mime_type }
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
export type OrderDetail = {
  order: OperationalRow
  items: OperationalRow[]
  history: OperationalRow[]
  shipments: OperationalRow[]
  related?: { returns: string[]; invoices: { id: string; reference: string }[]; settlements: string[] } | null
}
export const vendorOperations = {
  async list(resource: string, vendor: string | null, search: string, page: number, size = 25) {
    const { data, error } = await requireSupabase().rpc('admin_vendor_operational_list', {
      resource, target: vendor, q: search, page_number: page, page_size: size,
    })
    if (error) throw new Error(error.message)
    return data as unknown as { count: number; rows: OperationalRow[] }
  },
  async order(id: string) {
    const { data, error } = await requireSupabase().rpc('admin_vendor_order_detail', { target: id })
    if (error) throw new Error(error.message)
    return data as unknown as OrderDetail
  },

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

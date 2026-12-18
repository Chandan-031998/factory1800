import { requireSupabase } from '../lib/supabase'
import type { Database } from '../types/database.types'
import type { ReviewedDocument, VendorStatus } from './vendorAdmin'

export const categoryTabs = {
  all: 'Total requests',
  pending: 'Pending',
  under_review: 'Under review',
  corrections_requested: 'Corrections requested',
  approved: 'Approved',
  rejected: 'Rejected',
  history: 'Historical requests',
} as const

export type CategoryTab = keyof typeof categoryTabs
type RequestState = 'draft' | 'submitted' | 'under_review' | 'corrections_requested' | 'resubmitted' | 'approved' | 'rejected'
export type CategoryAction = 'start' | 'corrections' | 'approve' | 'reject'

type CategoryRequest = {
  id: string
  reference: string
  vendor_id: string
  category_id: string
  previous_request: string | null
  state: RequestState
  revision: number
  version: number
  submitted_at: string | null
  reviewed_by: string | null
  decided_at: string | null
  created_at: string
  updated_at: string
}

type CategoryRequestRow = CategoryRequest & {
  business_name: string
  store_name: string
  category_name: string
  parent_name: string | null
  approved_categories: string[]
  reason: string | null
  ready: boolean
}

type Checklist = {
  blockers: string[]
  requirements: {
    document_type: string
    expiry_required: boolean
    document_id: string | null
    filename: string | null
    expires_on: string | null
    state: string
  }[]
}

export type CategoryRequestDetail = CategoryRequest & {
  vendor_name: string
  vendor_status: VendorStatus
  allowed_actions: CategoryAction[]
  category: { name: string; parent_name: string | null }
  approved_categories: { id: string; name: string }[]
  checklist: Checklist
  versions: { version: number; reason: string; examples: string | null; checklist: Checklist; document_ids: string[]; submitted_at: string }[]
  documents: ReviewedDocument[]
  events: { id: number; action: string; state: RequestState; version: number; reason: string | null; actor_id: string | null; created_at: string }[]
}

type FunctionArgs<T extends keyof Database['public']['Functions']> = Database['public']['Functions'][T]['Args']
type AdminDocument = ReviewedDocument & { vendor_id: string; vendor_name: string }

export const vendorVerification = {
  async requests(filters: Omit<FunctionArgs<'vendor_category_request_list'>, 'side'>) {
    const { data, error } = await requireSupabase().rpc('vendor_category_request_list', { ...filters, side: 'admin' })
    if (error) throw new Error(error.message)
    return data as unknown as { rows: CategoryRequestRow[]; count: number; counts: Record<CategoryTab, number> }
  },

  async request(id: string) {
    const { data, error } = await requireSupabase().rpc('vendor_category_request_detail', { target: id, side: 'admin' })
    if (error) throw new Error(error.message)
    return data as unknown as CategoryRequestDetail
  },

  async decide(request: CategoryRequestDetail, operation: CategoryAction, reason: string, requestId: string) {
    const { error } = await requireSupabase().rpc('vendor_category_request_command', {
      target: request.id, supplier: request.vendor_id, category: request.category_id, side: 'admin', action: operation,
      expected_revision: request.revision, request_id: requestId, body: { reason },
    })
    if (error) throw new Error(error.message)
  },

  async taxonomy() {
    const { data, error } = await requireSupabase().from('categories').select('id,name,parent_id').order('name')
    if (error) throw new Error(error.message)
    return data ?? []
  },

  async documents(target: string | null, page_number: number) {
    const { data, error } = await requireSupabase().rpc('admin_vendor_documents', { target, page_number })
    if (error) throw new Error(error.message)
    return data as unknown as { rows: AdminDocument[]; count: number }
  },
}

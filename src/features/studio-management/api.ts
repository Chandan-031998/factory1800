import { newRequestId } from '../../lib/requestId'
import { requireSupabase } from '../../lib/supabase'
import type { Json } from '../../types/database.types'
import type { StudioField } from '../custom-studio/config'
import type { StudioRequestDetail } from '../custom-studio/api'
import { hasReferenceSignature, referenceFileType } from '../custom-studio/files'

export const managementKey = ['studio-management'] as const
export const managementPath = '/admin/custom-studio'
const workflowBucket = 'customisation-workflow'

export const statusLabels = {
  draft: 'Draft', submitted: 'Request submitted', under_review: 'Under review',
  additional_information_required: 'Additional information required', rejected: 'Request rejected',
  quotation_prepared: 'Quotation prepared', quotation_sent: 'Quotation sent', quotation_accepted: 'Quotation accepted',
  quotation_rejected: 'Quotation declined or revision requested', design_preparation: 'Design preparation',
  awaiting_design_approval: 'Awaiting design approval', design_revision_requested: 'Design revision requested',
  design_approved: 'Design approved', awaiting_payment: 'Awaiting payment', confirmed: 'Confirmed',
  in_production: 'In production', completed: 'Completed', cancelled: 'Cancelled', closed: 'Closed',
} as const
export type WorkflowStatus = keyof typeof statusLabels
export const statusLabel = (status: string) => statusLabels[status as WorkflowStatus] ?? status.replaceAll('_', ' ')
export const customerCanCancel = (status: string) => status === 'draft' || status === 'submitted'

export const components = ['base', 'fabric', 'material', 'stitching', 'embroidery', 'customisation', 'design', 'packaging', 'shipping', 'other'] as const
export type Charge = typeof components[number]
export type Line = {
  id?: string; component: Charge; description: string; quantity: number; unit_price_paise: number
  unit_internal_paise?: number; line_total_paise?: number
}
export interface Quote {
  id: string; request_id: string; version: number; number: string; status: string; quotation_date: string
  pricing_basis?: 'configured' | 'quoted'
  valid_until: string; estimated_delivery: string | null; production_days: number; advance_bps: number; tax_bps: number
  subtotal_paise: number; discount_paise: number; tax_paise: number; total_paise: number; advance_paise: number
  remaining_paise: number; internal_total_paise?: number; terms: string; items: Line[]; updated_at?: string
  customer_name: string; product_name: string; request_reference: string; sent_at: string | null
  customer_decision_at: string | null; customer_comment: string | null
}
export interface WorkflowFile { id: string; object_path: string; filename: string; mime_type: string; byte_size: number; uploaded?: boolean }
export interface Design {
  id: string; version: number; description: string; status: string; sent_at: string | null; files: WorkflowFile[]
  approval: { decision: string; feedback?: string; decided_at: string } | null
}
export interface StudioMessage {
  id: string; body: string; sender_kind: 'admin' | 'customer'; published_at: string
  mine: boolean; unread: boolean; read_by_recipient: boolean; files: WorkflowFile[]
}
export interface Workflow {
  quotes: Quote[]; designs: Design[]; messages: StudioMessage[]
  notes: { id: string; body: string; created_at: string; author_id: string }[]
  events: { id: string; operation: string; created_at: string; actor_id: string; details: Json }[]
  production: { id: string; status: string; confirmed_at: string; started_at: string | null; completed_at: string | null
    payment_reference?: string; verified_payment_paise?: number } | null
}
export interface RequestRow {
  id: string; reference: string; contact_name: string; contact_email: string; product_name: string; category_label: string
  quantity: number; min_budget_paise: number | null; max_budget_paise: number | null; delivery_date: string | null
  submitted_at: string; status: WorkflowStatus; quotation_number?: string | null; quotation_status?: string | null
  quotation_total?: number | null; design_version?: number | null; design_status?: string | null
}
export type Queue = 'requests' | 'quotations' | 'designs' | 'production'
export type Filters = { queue: Queue; q?: string; category?: string; status?: string; from?: string; to?: string; sort?: string; offset?: number; limit?: number }
export type Metric = 'total_requests' | 'new_requests' | 'under_review' | 'pending_quotations' | 'accepted_quotations' |
  'pending_design_approvals' | 'confirmed_orders' | 'in_production' | 'completed_orders' | 'cancelled_orders' | 'accepted_value' | 'acceptance_rate'
export interface Overview { metrics: Record<Metric, number>; trends: Series[]; demand: Series[]; recent: RequestRow[]; actions: RequestRow[] }
export type Series = { label: string; value: number }
export interface AdminCategory {
  id: string; slug: string; label: string; catalogue_category_id: string | null; subcategories: string[]; image_path: string | null
  minimum_quantity: number; indicative_price_paise: number | null; production_days: number | null; sort_order: number; is_active: boolean
}
export interface StudioSettings {
  id: string; is_active: boolean; max_quantity: number; max_attachments: number; abandon_after_days: number
  quotation_valid_days: number; default_advance_bps: number; default_quotation_terms: string
}
export interface ProductSettings {
  fixed_customer_price_paise?: number | null
  product_id: string; category_id: string | null; is_active: boolean; minimum_quantity: number
  additional_price_paise: number | null; production_days: number | null; instructions: string | null; supported_fields: string[] | null
}
export type FormField = StudioField & { section: 'design' | 'measurements'; active: boolean }

function data<T>(result: { data: unknown; error: { message: string } | null }) {
  if (result.error) throw new Error(result.error.message)
  return result.data as T
}

export const studioManagement = {
  async overview() { return data<Overview>(await requireSupabase().rpc('customisation_admin_overview')) },
  async requests(filters: Filters) {
    return data<{ total: number; rows: RequestRow[] }>(await requireSupabase().rpc('customisation_admin_requests', { filters }))
  },
  async request(id: string) {
    return data<StudioRequestDetail>(await requireSupabase().from('customisation_requests')
      .select('*,customisation_attachments(*),customisation_responses(*),customer_measurements(*),customisation_status_history(*)')
      .eq('id', id).not('submitted_at', 'is', null).single())
  },
  async workflow(target: string) {
    return data<Workflow>(await requireSupabase().rpc('customisation_workflow_detail', { target }))
  },
  async action<T = { id: string | null; status: WorkflowStatus }>(target: string, operation: string, payload: Json = {}) {
    return data<T>(await requireSupabase().rpc('customisation_workflow_action', { target, operation, payload }))
  },
  async categories() {
    return data<AdminCategory[]>(await requireSupabase().from('customisation_categories').select('*').order('sort_order').order('label'))
  },
  async catalogueCategories() {
    return data<{ id: string; name: string; parent_id: string | null }[]>(await requireSupabase().from('categories').select('id,name,parent_id').order('name'))
  },
  async saveCategory(category: Omit<AdminCategory, 'id'> & { id?: string }) {
    return category.id
      ? data<AdminCategory>(await requireSupabase().from('customisation_categories').update(category).eq('id', category.id).select().single())
      : data<AdminCategory>(await requireSupabase().from('customisation_categories').insert(category).select().single())
  },
  async settings() {
    return data<StudioSettings>(await requireSupabase().from('customisation_settings').select('*').eq('key', 'studio').single())
  },
  async saveSettings(settings: StudioSettings) {
    data(await requireSupabase().from('customisation_settings').update({ ...settings }).eq('id', settings.id).select().single())
  },
  async product(product_id: string) {
    return data<ProductSettings | null>(await requireSupabase().from('product_customisation_settings').select('*').eq('product_id', product_id).maybeSingle())
  },
  async configuredPrice(target: string) {
    return data<{unit_price_paise:number;tax_bps:number;production_days:number} | null>(
      await requireSupabase().rpc('admin_studio_configured_price',{target}))
  },
  async sendConfiguredPrice(target: string, expected_unit_price_paise: number) {
    return data<string>(await requireSupabase().rpc('admin_send_studio_configured_price',{target,expected_unit_price_paise}))
  },
  async saveProduct(settings: ProductSettings) {
    data(await requireSupabase().from('product_customisation_settings').upsert({ ...settings }, { onConflict: 'product_id' }).select().single())
  },
  async form(target: string) {
    return data<{ published: FormField[]; draft: FormField[] | null }>(await requireSupabase().rpc('customisation_admin_form', { target }))
  },
  async saveForm(target: string, fields: FormField[], publish: boolean) {
    data(await requireSupabase().rpc('customisation_admin_save_form', { target, fields: fields as unknown as Json, publish }))
  },
  async uploadCategory(file: File) {
    const extensions: Record<string, string> = { 'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp' }
    const extension = extensions[file.type]
    if (!extension || !file.size || file.size > 10 * 1024 * 1024) throw new Error('Choose a JPEG, PNG or WebP up to 10 MB.')
    const path = `custom-studio/${newRequestId()}.${extension}`
    data(await requireSupabase().storage.from('category-images').upload(path, file, { contentType: file.type }))
    return path
  },
  async clearCategoryUpload(path: string) {
    data(await requireSupabase().storage.from('category-images').remove([path]))
  },
  async pdf(id: string, number: string) {
    const result = await requireSupabase().functions.invoke<Blob>('customisation-quotation-pdf', { body: { quotation_id: id } })
    const pdf = data<Blob>(result)
    if (!(pdf instanceof Blob) || pdf.type !== 'application/pdf') throw new Error('Quotation PDF was not returned.')
    downloadBlob(pdf, `${number}.pdf`)
  },
}

export async function uploadWorkflowFile(target: string, id: string, parent: 'message' | 'design', file: File) {
  const mime = referenceFileType(file)
  if (!mime || !file.size || file.size > 10 * 1024 * 1024 || !await hasReferenceSignature(file, mime)) {
    throw new Error('Choose a JPEG, PNG, WebP or PDF up to 10 MB.')
  }
  const reservation = await studioManagement.action<WorkflowFile>(target, 'file_reserve', {
    id, parent, filename: file.name, mime, bytes: file.size,
  })
  const result = await requireSupabase().storage.from(workflowBucket).upload(reservation.object_path, file, { contentType: mime, upsert: false })
  if (result.error) {
    const bucket = requireSupabase().storage.from(workflowBucket)
    const removal = await bucket.remove([reservation.object_path])
    if (!removal.error) await studioManagement.action(target, 'file_remove', { id: reservation.id }).catch(() => undefined)
    throw new Error(result.error.message)
  }
  return { ...reservation, uploaded: true }
}

export async function removeWorkflowFile(target: string, file: WorkflowFile) {
  data(await requireSupabase().storage.from(workflowBucket).remove([file.object_path]))
  await studioManagement.action(target, 'file_remove', { id: file.id })
}

export async function workflowFileUrl(file: WorkflowFile, download = false) {
  return data<{ signedUrl: string }>(await requireSupabase().storage.from(workflowBucket)
    .createSignedUrl(file.object_path, 60, download ? { download: file.filename } : undefined)).signedUrl
}

export function downloadBlob(blob: Blob, filename: string) {
  const url = URL.createObjectURL(blob)
  const link = document.createElement('a')
  link.href = url
  link.download = filename
  link.click()
  window.setTimeout(() => URL.revokeObjectURL(url), 1000)
}

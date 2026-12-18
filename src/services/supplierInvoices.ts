import { requireSupabase } from '../lib/supabase'
import type { Database, Json } from '../types/database.types'
import { vendorQueryKey } from './vendorAdmin'

export const invoiceBase = '/admin/vendors/vendor-invoices'
export const invoiceQueryKey = [...vendorQueryKey, 'supplier-invoices'] as const
const bucket = 'supplier-invoice-originals'

export type InvoiceState = 'draft' | 'submitted' | 'under_review' | 'corrections_requested' | 'resubmitted' | 'approved' | 'rejected'
export type InvoiceAction = 'create' | 'save' | 'submit' | 'start' | 'corrections' | 'approve' | 'reject' | 'flag'
export type TaxMode = 'none' | 'inclusive' | 'exclusive'
export type InvoiceCandidate = {
  item_id: string; order_id: string; order_number: string; product_name: string; variant_description: string | null
  quantity: number; agreed_unit_paise: number; delivered_at?: string
}

export type InvoiceLine = InvoiceCandidate & {
  reported_unit_paise: number; agreed_paise: number; reported_paise: number; currently_eligible: boolean
  earning_id: string | null; settlement_id: string | null; settlement_status: string | null
  eligible_earning_paise: number; matched_paise: number
}
export type InvoiceDocument = { id: string; filename: string; size_bytes: number; available?: boolean }
export type InvoiceVersion = {
  number: number; submitted_at: string | null; author_side: 'admin' | 'vendor'
  supplier_number: string | null; invoice_date: string | null; received_date: string | null
  supplier_business: string | null; supplier_tax_id: string | null
  document_id: string | null; document: InvoiceDocument | null
  subtotal_paise: number | null; tax_paise: number; tax_mode: TaxMode; adjustment_paise: number
  adjustment_reason: string | null; total_paise: number | null; shared_notes: string | null; internal_note: string | null
  lines: InvoiceLine[]
}
type InvoiceHeader = {
  id: string; reference: string; vendor_id: string; vendor_name: string; state: InvoiceState; origin: 'admin' | 'vendor'; updated_at: string
}
type InvoiceRow = InvoiceHeader & {
  supplier_number: string | null; invoice_date: string | null; received_date: string | null; total_paise: number | null
}
export type InvoiceDetail = InvoiceHeader & {
  revision: number; version: number; approved_version: number | null; allowed_actions: InvoiceAction[]
  versions: InvoiceVersion[]
  events: { id: number; version: number; action: InvoiceAction; state: InvoiceState; actor_side: string; actor_id: string | null; reason: string | null; occurred_at: string }[]
}
type CommandResult = { id: string; reference: string; state: InvoiceState; revision: number; version: number }
type ListArgs = Database['public']['Functions']['supplier_invoice_list']['Args']

export const supplierInvoices = {
  async list(filters: Omit<ListArgs, 'side'>) {
    const { data, error } = await requireSupabase().rpc('supplier_invoice_list', { ...filters, side: 'admin' })
    if (error) throw new Error(error.message)
    return data as unknown as {
      count: number; rows: InvoiceRow[]
      summary: { recorded_paise: string; approved_paise: string; awaiting: number; corrections_requested: number; rejected: number }
    }
  },
  async detail(target: string) {
    const { data, error } = await requireSupabase().rpc('supplier_invoice_detail', { target, side: 'admin' })
    if (error) throw new Error(error.message)
    return data as unknown as InvoiceDetail
  },
  async candidates(supplier: string, target: string, search: string, page_number: number) {
    const { data, error } = await requireSupabase().rpc('supplier_invoice_candidates', { side: 'admin', supplier, target, search, page_number })
    if (error) throw new Error(error.message)
    return data as unknown as { count: number; rows: InvoiceCandidate[] }
  },
  async command(target: string | null, supplier: string, action: InvoiceAction, expected_revision: number, request_id: string, body: Json = {}) {
    const { data, error } = await requireSupabase().rpc('supplier_invoice_command', {
      target, supplier, side: 'admin', action, expected_revision, request_id, body,
    })
    if (error) throw new Error(error.message)
    return data as unknown as CommandResult
  },
  async uploadOriginal(invoice: string, file: File, objectId: string) {
    const client = requireSupabase()
    const { data, error } = await client.auth.getUser()
    if (error || !data.user) throw new Error('Sign in to upload the original invoice.')
    const path = `${invoice}/${data.user.id}/${objectId}.pdf`
    const uploaded = await client.storage.from(bucket).upload(path, file, { contentType: 'application/pdf', upsert: false })
    if (uploaded.error) throw new Error(uploaded.error.message)
    return path
  },
  async registerOriginal(target: string, object_path: string, filename: string) {
    const { data, error } = await requireSupabase().rpc('supplier_invoice_register_original', { target, side: 'admin', object_path, filename })
    if (error) throw new Error(error.message)
    return data as unknown as InvoiceDocument
  },
  async original(target: string, version_number: number, download = false) {
    const client = requireSupabase()
    const { data, error } = await client.rpc('supplier_invoice_original', { target, side: 'admin', version_number })
    if (error) throw new Error(error.message)
    const location = data as { bucket: string; path: string; filename: string }
    const signed = await client.storage.from(location.bucket).createSignedUrl(location.path, 60, { download: download ? location.filename : false })
    if (signed.error) throw new Error(signed.error.message)
    return signed.data.signedUrl
  },
}

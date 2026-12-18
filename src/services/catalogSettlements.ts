import { requireSupabase } from '../lib/supabase'
import type { Database, Json } from '../types/database.types'
import { vendorQueryKey } from './vendorAdmin'

export const settlementsBase = '/admin/vendors/settlements'
export const settlementKey = [...vendorQueryKey, 'catalog-settlements'] as const
type Args<T extends keyof Database['public']['Functions']> = Database['public']['Functions'][T]['Args']
export type State = 'pending' | 'processing' | 'completed' | 'disputed' | 'failed'
export type SettlementInvoice = { id: string; reference: string; version: number; supplier_number: string; total_paise: number
  covered_agreed_paise: number; matching_line_paise: number; covered_lines: number; invoice_lines: number }
export type SettlementItem = { item_id: string; name: string; variant: string | null; quantity: number; unit_paise: number }
type SettlementRow = { id: string; vendor_id: string; vendor_name: string; status: State; cycle_start: string; cycle_end: string
  payable_paise: string; confirmed_paise: string | null; payment_reference: string | null }
export type SettlementAction = 'processing' | 'failed' | 'retry' | 'question' | 'resolve' | 'adjust' | 'payment' | 'reconcile'
export type SettlementStatement = SettlementRow & {
  reference: string; revision: number; currency: 'INR'; gross_paise: string; deductions_paise: string; remaining_paise: string | null
  bank_confirmed_at: string | null; payment_date: string | null; payment_method: string | null; question_open: boolean; allowed_actions: SettlementAction[]
  company: { business_name?: string; business_address?: string; support_email?: string }; vendor_contact: string | null
  invoices: SettlementInvoice[]
  lines: { id: string; type: string; amount_paise: string; order_id: string | null; order_reference: string | null; customer_order_reference: string | null
    items: SettlementItem[]; snapshot: boolean; date: string; reason: string | null }[]
  history: { id: number; action: string; date: string; status: State | null; invoice: SettlementInvoice | null; reason: string | null
    actor: string | null; proof_available: boolean }[]
}
type SettlementSummary = Record<'eligible_paise' | 'awaiting_paise' | 'processing_paise' | 'confirmed_paise' | 'outstanding_paise' | 'disputed_paise' | 'deductions_paise', string> & {
  historical_confirmations: number
}

export const settlements = {
  async list(args: Omit<Args<'catalog_settlement_list'>, 'side'>) {
    const { data, error } = await requireSupabase().rpc('catalog_settlement_list', { ...args, side: 'admin' })
    if (error) throw new Error(error.message)
    return data as unknown as { count: number; rows: SettlementRow[]; summary: SettlementSummary }
  },
  async preview(args: Args<'catalog_settlement_preview'>) {
    const { data, error } = await requireSupabase().rpc('catalog_settlement_preview', args)
    if (error) throw new Error(error.message)
    return data as unknown as { count: number; gross_paise: string; preview_token: string; rows: {
      order_id: string; order_reference: string; customer_order_reference: string; gross_paise: number
      delivered_at: string; items: SettlementItem[]; invoices: SettlementInvoice[]
    }[] }
  },
  async command(target: string | null, supplier: string, operation: SettlementAction | 'create', expected_revision: number, request_id: string, body: Json) {
    const { data, error } = await requireSupabase().rpc('catalog_settlement_command', { target, supplier, operation, side: 'admin', expected_revision, request_id, body })
    if (error) throw new Error(error.message)
    return data as unknown as { id: string; revision: number; status: State }
  },
  async statement(target: string) {
    const { data, error } = await requireSupabase().rpc('catalog_settlement_statement', { target, side: 'admin' })
    if (error) throw new Error(error.message)
    return data as unknown as SettlementStatement
  },
  async uploadProof(target: string, file: File, object: string) {
    const client = requireSupabase()
    const { data, error } = await client.auth.getUser()
    if (error || !data.user) throw new Error('Sign in to attach payment proof.')
    const path = `${target}/${data.user.id}/${object}.pdf`
    const upload = await client.storage.from('catalog-settlement-proofs').upload(path, file, { upsert: false, contentType: 'application/pdf' })
    if (upload.error) throw new Error(upload.error.message)
    return path
  },
  async proof(target: string) {
    const client = requireSupabase()
    const { data, error } = await client.rpc('catalog_settlement_proof', { target })
    if (error) throw new Error(error.message)
    const location = data as { bucket: string; path: string }
    const link = await client.storage.from(location.bucket).createSignedUrl(location.path, 60, { download: 'payment-proof.pdf' })
    if (link.error) throw new Error(link.error.message)
    return link.data.signedUrl
  },
}

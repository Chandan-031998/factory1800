import { requireSupabase } from '../lib/supabase'
import type { Database, Json } from '../types/database.types'
import { vendorQueryKey } from './vendorAdmin'

export const supportBase = '/admin/vendors/support'
export const supportKey = [...vendorQueryKey,'support-v7'] as const
const bucket = 'vendor-support-attachments'
type Args = Database['public']['Functions']['vendor_support_list']['Args']
export type SupportStatus = 'open' | 'in_progress' | 'awaiting_vendor' | 'resolved' | 'closed'
export type SupportAttachment = { id: string; filename: string; mime_type: string; size_bytes: number }
type AttachmentInput = { path: string; filename: string }
export type SupportMessage = { id: string; body: string; author_role: 'admin' | 'vendor' | 'legacy'; created_at: string
  attachments: SupportAttachment[]; legacy_attachment: boolean }
export type Related = { kind: string; id: string; product_id: string | null }
export type RelatedCandidate = { id: string; label: string; reference: string | null }
type TicketRow = { id: string; reference: string; vendor_id: string; subject: string; category: string; priority: string
  status: SupportStatus; created_at: string; updated_at: string; store_name: string; unread: boolean }
type SupportSummary = Record<'total' | SupportStatus | 'urgent' | 'unread',number>
export type SupportConfig = { categories: Record<string,string>; priorities: string[]; states: SupportStatus[]; related_types: Record<string,string>
  attachment_max_count: number; attachment_max_bytes: number; attachment_mime_types: string[] }
export type TicketDetail = {
  ticket: TicketRow & { description: string; origin: 'admin' | 'vendor' | 'legacy'; revision: number; related: Related | null; attachments: SupportAttachment[] }
  actions: { reply: boolean; reopen: boolean; priority: boolean; statuses: SupportStatus[] }
  messages: SupportMessage[]; next_before: string | null
  history: { id: number; created_at: string; action: string; side: string | null; previous_status: string | null
    status: string | null; priority: string | null; reason: string | null }[]
}

export const support = {
  async config() {
    const { data,error } = await requireSupabase().rpc('vendor_support_config',{side:'admin'})
    if (error) throw new Error(error.message)
    return data as unknown as SupportConfig
  },
  async list(filters: Omit<Args,'side'>) {
    const { data,error } = await requireSupabase().rpc('vendor_support_list',{...filters,side:'admin'})
    if (error) throw new Error(error.message)
    return data as unknown as { count: number; rows: TicketRow[]; summary: SupportSummary }
  },
  async candidates(supplier: string, kind: string, search: string, page_number: number) {
    const { data,error } = await requireSupabase().rpc('vendor_support_record_candidates',{side:'admin',supplier,kind,search,page_number})
    if (error) throw new Error(error.message)
    return data as unknown as { count: number; rows: RelatedCandidate[] }
  },
  async detail(target: string, before_message?: string) {
    const { data,error } = await requireSupabase().rpc('vendor_support_detail',{target,side:'admin',before_message})
    if (error) throw new Error(error.message)
    return data as unknown as TicketDetail
  },
  async markRead(target: string, seen_revision: number) {
    const { error } = await requireSupabase().rpc('vendor_support_mark_read',{target,side:'admin',seen_revision})
    if (error) throw new Error(error.message)
  },
  async command(target: string | null, supplier: string, operation: string, expected_revision: number, request_id: string, body: Json) {
    const { data,error } = await requireSupabase().rpc('vendor_support_command',{
      target,supplier,side:'admin',operation,expected_revision,request_id,body,
    })
    if (error) throw new Error(error.message)
    return data as unknown as { id: string; reference: string; status: SupportStatus; revision: number; message_id: string | null }
  },
  async upload(supplier: string, scope: string, objectId: string, extension: string, file: File): Promise<AttachmentInput> {
    const client = requireSupabase()
    const { data,error } = await client.auth.getUser()
    if (error || !data.user) throw new Error('Sign in to attach a file.')
    const path = `${supplier}/${data.user.id}/${scope}/${objectId}.${extension}`
    const result = await client.storage.from(bucket).upload(path,file,{contentType:file.type,upsert:false})
    if (result.error) throw new Error(result.error.message)
    return { path,filename:file.name }
  },
  async sign(ticket_id: string, attachment_id: string, download: boolean) {
    const { data,error } = await requireSupabase().functions.invoke<{ signed_url: string; filename: string; mime_type: string }>(
      'vendor-support-attachment',{body:{ticket_id,attachment_id,download}},
    )
    if (error || !data?.signed_url) throw new Error('The private attachment is unavailable.')
    return data
  },
}

export function adminRelatedLink(related: Related) {
  const { kind,id } = related
  if (!/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(id)) return null
  const paths = new Map([
    ['product',`/admin/vendors/products/${id}`],['assignment',`/admin/vendors/assignments/${id}`],
    ['order',`/admin/vendors/orders/${id}`],['quotation',`/admin/vendors/quotations/${id}`],
    ['studio',`/admin/custom-studio/requests/${id}`],['return',`/admin/vendors/returns/${id}`],
    ['invoice',`/admin/vendors/vendor-invoices/${id}`],['settlement',`/admin/vendors/settlements/${id}`],
    ['category_request',`/admin/vendors/categories/${id}`],
  ])
  return paths.get(kind) ?? null
}

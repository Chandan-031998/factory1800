import { useQuery } from '@tanstack/react-query'
import { requireSupabase } from '../../lib/supabase'
import type { Json } from '../../types/database.types'
import type { StudioConfiguration, StudioField } from './config'
import type { ReferenceAttachment, StudioDraft } from './draft'
import { referenceFileType } from './files'

export const studioBucket = 'customisation-references'
export const studioOrdersKey = ['customisation-orders'] as const

export interface StudioAttachment {
  id: string
  field_key: string | null
  filename: string
  mime_type: string
  byte_size: number
  object_path: string
  cleanup_pending: boolean
}

export interface StudioRequest {
  id: string
  reference: string | null
  status: 'draft' | 'submitted' | 'under_review' | 'cancelled' | 'closed'
  product_name: string | null
  category_label: string | null
  subcategory: string | null
  customisation_type: string | null
  quantity: number | null
  min_budget_paise: number | null
  max_budget_paise: number | null
  delivery_date: string | null
  occasion_date: string | null
  delivery_pin: string | null
  contact_name: string | null
  contact_email: string | null
  contact_phone: string | null
  instructions: string | null
  created_at: string
  submitted_at: string | null
  draft_revision: string
  draft: Partial<StudioDraft>
  design_specifications: { occasion?: string; references?: string }
  customisation_attachments?: StudioAttachment[]
}

type Response = { id: string; section: string; definition: StudioField; value: Json }
type Measurement = { sizing_method: string; standard_size: string | null; unit: string | null; measurements: Record<string, Json> }
type History = { id: string; status: StudioRequest['status']; created_at: string }
export interface StudioRequestDetail extends StudioRequest {
  customisation_responses: Response[]
  customer_measurements: Measurement | null
  customisation_status_history: History[]
}

const client = requireSupabase
const bucket = () => client().storage.from(studioBucket)

function checked<T>(result: { data: T; error: { message: string } | null }): NonNullable<T> {
  if (result.error) throw new Error(result.error.message)
  if (result.data == null) throw new Error('The request could not be loaded.')
  return result.data
}

export function useStudioConfiguration(product?: string) {
  return useQuery({
    queryKey: ['customisation-configuration', product ?? null],
    queryFn: async () => checked(await client().rpc('customisation_configuration', { product })) as unknown as StudioConfiguration,
    staleTime: 300_000,
  })
}

export interface StudioCatalogueOption { slug: string; name: string; subcategory: string | null }

export function useStudioCatalogue(category: string, page: number) {
  return useQuery({
    queryKey: ['customisation-catalogue', category, page],
    queryFn: async () => checked(await client().rpc('customisation_catalogue_options', { category, page_number: page })) as unknown as
      { items: StudioCatalogueOption[]; total: number },
    staleTime: 60_000,
  })
}

export async function loadStudioRequest(id: string, customer: string) {
  return checked(await client().from('customisation_requests')
    .select('*,customisation_attachments(*),customisation_responses(*),customer_measurements(*),customisation_status_history(*)')
    .eq('id', id).eq('customer_id', customer).single()) as unknown as StudioRequestDetail
}

export async function listStudioRequests(customer: string, offset: number) {
  return checked(await client().from('customisation_requests').select('*,customisation_attachments(*)')
    .eq('customer_id', customer).order('created_at', { ascending: false }).order('id')
    .range(offset, offset + 19)) as unknown as StudioRequest[]
}

export async function saveStudioRequest(target: string, draft: StudioDraft) {
  return checked(await client().rpc('customisation_save_draft', {
    target, payload: { ...draft, name: draft.name.trim(), email: draft.email.trim(), pin: draft.pin.trim() },
  })) as unknown as StudioRequest
}

export async function uploadStudioAttachment(target: string, attachment: ReferenceAttachment) {
  const { id, fieldKey, file } = attachment
  const mime = referenceFileType(file)
  if (!mime || !await hasReferenceSignature(file, mime)) throw new Error(`${file.name} is not a supported image or PDF.`)
  const reserved = checked(await client().rpc('customisation_reserve_attachment', {
    target, attachment: id, field: fieldKey ?? null, filename: file.name, mime, bytes: file.size,
  })) as unknown as StudioAttachment
  const upload = await bucket().upload(reserved.object_path, file, { contentType: mime, upsert: false })
  if (upload.error) {
    // An interrupted response can leave an uploaded object. The database verifies its metadata on submission.
    const existing = await bucket().info(reserved.object_path)
    if (existing.error || existing.data?.size !== file.size || existing.data.contentType !== mime) {
      throw new Error(upload.error.message)
    }
  }
  return reserved
}

async function hasReferenceSignature(file: File, mime: string) {
  const bytes = new Uint8Array(await file.slice(0, 12).arrayBuffer())
  const text = new TextDecoder('ascii').decode(bytes)
  if (mime === 'image/jpeg') return bytes[0] === 255 && bytes[1] === 216 && bytes[2] === 255
  if (mime === 'image/png') return [137, 80, 78, 71, 13, 10, 26, 10].every((value, index) => bytes[index] === value)
  if (mime === 'image/webp') return text.startsWith('RIFF') && text.slice(8) === 'WEBP'
  return text.startsWith('%PDF-')
}

export async function removeStudioAttachment(target: string, attachment: StudioAttachment) {
  const removal = await bucket().remove([attachment.object_path])
  if (removal.error) throw new Error(removal.error.message)
  const result = await client().rpc('customisation_remove_attachment', { target, attachment: attachment.id })
  if (result.error) throw new Error(result.error.message)
}

export async function studioAttachmentUrl(attachment: StudioAttachment, download = false) {
  return checked(await bucket().createSignedUrl(attachment.object_path, 60, download ? { download: attachment.filename } : undefined)).signedUrl
}

export async function submitStudioRequest(target: string, revision: string) {
  return checked(await client().rpc('customisation_submit', { target, revision })) as unknown as StudioRequest
}

export async function cancelStudioRequest(target: string) {
  const { error } = await client().rpc('customisation_update_status', { target, next_status: 'cancelled' })
  if (error) throw new Error(error.message)
}

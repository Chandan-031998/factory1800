import { requireSupabase } from '../lib/supabase'

export const vendorWorkspaceKey = ['vendor-workspace'] as const
export const profileFields = {
  store_name: 'Store name',
  business_description: 'Business description',
  website_url: 'Website',
  business_email: 'Business email',
  business_phone: 'Business phone',
} as const

type Field = keyof typeof profileFields
export type ProfileValues = Partial<Record<Field, string | null>>
export type ProfileChange = {
  id: string
  state: 'pending' | 'approved' | 'rejected'
  proposed: ProfileValues
  baseline: ProfileValues
  review_note: string | null
  created_at: string
  reviewed_at: string | null
}
type ChangeInbox = { profile: ProfileValues; can_submit: boolean; count: number; rows: ProfileChange[] }
export type Preferences = { low_stock: boolean; reminders: boolean; can_edit: boolean }
export type InboxRow = {
  id: string
  title: string
  body: string
  read_at: string | null
  created_at: string
  destination?: string | null
  request_id?: string | null
}
type Inbox = { count: number; unread: number; rows: InboxRow[] }
type MetricGroup = Record<string, number | string | Record<string, number>>
type Performance = {
  current: MetricGroup
  period: Record<string, number>
  settlements: Record<string, string | number>
  invoices: Record<string, string | number>
  submission_stock: Record<string, number>
  posted_earning_paise: string
  assignment_count: number
  assignments: {
    assignment_id: string | null; product_id: string | null; product_name: string
    fulfilments: number; ordered_units: number; delivered_units: number; cancelled_units: number
  }[]
}
type Ratings = {
  count: number
  rows: { product_id: string; product_name: string; review_count: number; average_rating: number; ratings: Record<string, number> }[]
}

function result<T>({data,error}: {data: unknown; error: {message: string} | null}) {
  if (error) throw new Error(error.message)
  return data as T
}

export const vendorWorkspace = {
  async profile(target: string, side: 'admin' | 'vendor', page_number = 1, change_id?: string) {
    return result<ChangeInbox>(await requireSupabase().rpc('vendor_profile_change_inbox', {target,side,page_number,change_id}))
  },
  async submitProfile(target: string, request_id: string, changes: ProfileValues) {
    return result<{id: string; state: string}>(await requireSupabase().rpc('vendor_submit_profile_change', {target,request_id,changes}))
  },
  async reviewProfile(target: string, change_id: string, approve: boolean, note: string) {
    return result<{id: string; state: string}>(await requireSupabase().rpc('admin_review_vendor_profile_change', {target,change_id,approve,note}))
  },
  async preferences(target: string, patch?: Pick<Preferences,'low_stock' | 'reminders'>) {
    return result<Preferences>(await requireSupabase().rpc('vendor_inbox_preferences', {target,...patch}))
  },
  async inbox(target: string, page_number: number, studio = false) {
    const client = requireSupabase()
    return result<Inbox>(await (studio ? client.rpc('studio_vendor_notification_inbox', {target,page_number})
      : client.rpc('vendor_notification_inbox', {target,page_number})))
  },
  async read(target: string, studio: boolean, notification_id?: string) {
    const client = requireSupabase()
    return result<number>(await (studio ? client.rpc('mark_inbox_read', {scope:'studio',target,notification_id})
      : client.rpc('vendor_mark_notifications_read', {target,notification_id})))
  },
  async performance(target: string, start_day: string, end_day: string, page_number: number) {
    return result<Performance>(await requireSupabase().rpc('vendor_performance_report', {target,start_day,end_day,page_number}))
  },
  async ratings(target: string, page_number: number) {
    return result<Ratings>(await requireSupabase().rpc('vendor_published_review_ratings', {target,page_number}))
  },
}

import { useQuery } from '@tanstack/react-query'
import { Link, useParams } from 'react-router-dom'
import { requireSupabase } from '../../../lib/supabase'
import { vendorDate, vendorMoney } from './format'
import { VendorHeading, VendorLoading, VendorStatusBadge } from './shared'

type Kind = 'return' | 'assignment' | 'legacy_quotation'

const records = {
  return: { title: 'Vendor return case', list: '/admin/vendors/returns' },
  assignment: { title: 'Catalogue assignment', list: '/admin/vendors/assignments' },
  legacy_quotation: { title: 'Legacy custom-request quotation', list: '/admin/vendors/quotations/legacy' },
}

export function VendorRecordDetail({ kind }: { kind: Kind }) {
  const { id = '' } = useParams()
  const { title, list } = records[kind]
  const validId = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(id)
  const query = useQuery({
    queryKey: ['admin', 'vendor-linked-record', kind, id],
    enabled: validId,
    retry: false,
    queryFn: async () => {
      const supabase = requireSupabase()
      const { data, error } = await (kind === 'return'
        ? supabase.rpc('vendor_return_record', { target: id, side: 'admin' })
        : supabase.rpc('admin_vendor_archived_record', { target: id, kind }))
      if (error) throw error
      return data as Record<string, string | number | null>
    },
  })
  const record = query.data
  const fields = !record ? [] : kind === 'return' ? [
    ['Reference', record.reference], ['Product snapshot', record.product_name], ['Variant snapshot', record.variant_description],
    ['Order quantity', record.quantity], ['Vendor order item ID', record.vendor_order_item_id],
    ['Requested', vendorDate(String(record.created_at ?? ''))],
  ] : kind === 'assignment' ? [
    ['Assignment ID', record.assignment_id], ['Product', record.product_name], ['Category', record.category],
    ['Unit supply price', typeof record.supply_price_paise === 'number' ? vendorMoney(record.supply_price_paise / 100, 'INR') : null],
    ['Preparation days', record.preparation_days], ['Assigned', vendorDate(String(record.created_at ?? ''))],
    ['Confirmed', vendorDate(String(record.confirmed_at ?? ''))], ['Ended', vendorDate(String(record.ended_at ?? ''))],
    ['End reason', record.end_reason],
  ] : [
    ['Quotation ID', record.id], ['Legacy request ID', record.request_id],
    ['Proposed price', typeof record.proposed_customer_price === 'number' && record.currency
      ? vendorMoney(record.proposed_customer_price, String(record.currency)) : null],
    ['Estimated delivery days', record.estimated_delivery_days], ['Valid until', vendorDate(String(record.valid_until ?? ''))],
    ['Created', vendorDate(String(record.created_at ?? ''))],
  ]

  return <>
    <VendorHeading title={title}><Link className="admin-button" to={list}>Back to list</Link></VendorHeading>
    {validId && query.isPending && <VendorLoading />}
    {(!validId || query.isError || (query.isSuccess && !record)) &&
      <p className="admin-error" role="alert">This record is unavailable.</p>}
    {record && <section className="admin-panel admin-vendor-panel">
      <header><h2>Record details</h2><VendorStatusBadge status={String(record.status ?? record.state)} /></header>
      <dl className="admin-kv admin-vendor-breakable">
        {fields.map(([label, value]) => <div key={label} style={{ display: 'contents' }}><dt>{label}</dt><dd>{value ?? '—'}</dd></div>)}
      </dl>
      <div className="admin-vendor-actions">
        {record.vendor_id && <Link to={`/admin/vendors/${record.vendor_id}`}>Vendor profile</Link>}
        {record.vendor_order_id && <Link to={`/admin/vendors/orders/${record.vendor_order_id}`}>Vendor fulfilment {record.order_number}</Link>}
        {record.customer_return_id && <Link to={`/admin/returns?selected=${record.customer_return_id}`}>Customer return request</Link>}
        {record.product_id && <Link to={`/admin/products/${record.product_id}/edit`}>Curated product</Link>}
        {record.product_id && record.state !== 'ended' &&
          <Link to={`/admin/vendors/assignments?assign=${record.product_id}`}>Manage product assignments</Link>}
      </div>
    </section>}
  </>
}

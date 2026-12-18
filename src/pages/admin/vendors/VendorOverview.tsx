import { useState, type ReactNode } from 'react'
import { useQuery } from '@tanstack/react-query'
import { ArrowRight } from 'lucide-react'
import { Link } from 'react-router-dom'
import { useAuth } from '../../../context/AuthContext'
import { hasAdminMfa } from '../../../lib/adminMfa'
import { vendorAdmin, vendorQueryKey, vendorStatusLabels, type VendorDashboard, type VendorStatus } from '../../../services/vendorAdmin'
import { invoiceMoney } from './invoiceAmounts'
import { vendorDate, vendorDateInput } from './format'
import { VendorEmpty, VendorHeading, VendorLoading, VendorRefresh, VendorTable } from './shared'

const root = '/admin/vendors'
const asOf = new Intl.DateTimeFormat('en-IN', { timeZone:'Asia/Kolkata', dateStyle:'medium', timeStyle:'short' })
const shortcuts = {
  approvals: `${root}/approvals`,
  datasets: `${root}/products?status=pending_review`,
  assignments: `${root}/assignments?assignment=assigned`,
  categories: `${root}/categories?status=pending`,
  quotes: `${root}/quotations?tab=awaiting_admin_response`,
  invoices: `${root}/vendor-invoices?status=awaiting`,
  pending: `${root}/settlements?status=pending`,
  disputed: `${root}/settlements?status=disputed`,
  support: `${root}/support?status=open`,
}

function useVendorOverview(enabled = true) {
  const [from, setFrom] = useState(() => vendorDateInput(new Date(Date.now()-29*86_400_000)))
  const [to, setTo] = useState(() => vendorDateInput(new Date()))
  const validRange = Boolean(from && to && from<=to && (Date.parse(to)-Date.parse(from))/86_400_000<=365)
  const query = useQuery({
    queryKey: [...vendorQueryKey, 'dashboard', from, to],
    queryFn: () => vendorAdmin.overview(from,to),
    enabled: enabled && validRange,
    retry: false,
  })
  return { from, setFrom, to, setTo, validRange, query }
}

type MetricRow = { label: string; value: number | string; to?: string; basis?: string }

function Metrics({ rows }: { rows: MetricRow[] }) {
  return <dl className="vendor-dashboard-metrics">{rows.map(({ label, value, to, basis }) => {
    const name = to ? <Link to={to}>{label}<ArrowRight size={13} aria-hidden="true" /></Link> : label
    return <div key={label}><dt>{name}</dt><dd>{typeof value==='number'?value.toLocaleString('en-IN'):value}</dd>
      {basis && <dd className="vendor-dashboard-basis">{basis}</dd>}</div>
  })}</dl>
}

function Panel({ title, children, to }: { title: string; children: ReactNode; to?: string }) {
  return <section className="admin-panel vendor-dashboard-panel">
    <header><h3>{title}</h3>{to && <Link to={to}>Open workspace <ArrowRight aria-hidden="true" /></Link>}</header>
    {children}
  </section>
}

function Bars({ rows, empty }: { rows: { label: string; value: number }[]; empty: string }) {
  const max = Math.max(1,...rows.map(row=>row.value))
  return rows.length ? <div className="admin-bars">{rows.map(row=><div className="admin-bar" key={row.label}>
    <span>{row.label}</span><i aria-hidden="true"><span style={{width:`${row.value/max*100}%`}} /></i><b>{row.value.toLocaleString('en-IN')}</b>
  </div>)}</div> : <VendorEmpty>{empty}</VendorEmpty>
}

function Activity({ rows }: { rows: VendorDashboard['activity'] }) {
  const destinations: Record<VendorDashboard['activity'][number]['kind'], string> = {
    dataset: 'products/', quotation: 'quotations/', category: 'categories/', invoice: 'vendor-invoices/',
    assignment: 'assignments?assign=', assignment_notice: 'assignments?assign=', order: 'orders/',
    settlement: 'settlements/', support: 'support/', account: '',
  }
  const labels: Record<VendorDashboard['activity'][number]['kind'], string> = {
    dataset: 'Dataset', quotation: 'Quotation', category: 'Category request', invoice: 'Invoice', assignment: 'Assignment',
    assignment_notice: 'Assignment', order: 'Fulfilment', settlement: 'Settlement', support: 'Support', account: 'Vendor account',
  }
  const actionLabel = (action: string) => action.replace(/^(vendor\.support_|catalog\.settlement_|catalog\.vendor_|catalog\.|vendor\.)/, '')
    .replace('paid_v6', 'payment recorded').replaceAll('_', ' ')
  return rows.length ? <VendorTable columns={['Record', 'Action', 'Recorded (IST)']}>
    {rows.map(row=><tr key={`${row.kind}:${row.key}:${row.target}`}>
      <td><Link className="admin-vendor-table-link" to={`${root}/${destinations[row.kind]}${row.target}`}>
        {labels[row.kind]} <span className="vendor-dashboard-reference">{row.target.slice(0,8)}</span>
      </Link></td>
      <td>{actionLabel(row.action)}</td>
      <td><time dateTime={row.occurred_at}>{vendorDate(row.occurred_at)}</time></td>
    </tr>)}
  </VendorTable> : <VendorEmpty>No dashboard activity in this date range.</VendorEmpty>
}

export function CompactVendorOverview() {
  const { session } = useAuth()
  const mfaVerified = hasAdminMfa(session)
  const { query } = useVendorOverview(mfaVerified)
  const current = mfaVerified ? query.data?.current : undefined
  return <section className="admin-panel admin-vendor-panel">
    <header><h2>Vendor Overview</h2><Link className="admin-vendor-table-link" to={`${root}/dashboard`}>Open dashboard <ArrowRight size={13} /></Link></header>
    {query.isLoading && <VendorLoading />}
    {mfaVerified && query.isError && <p className="admin-error" role="status">Vendor metrics unavailable. <button type="button" onClick={()=>void query.refetch()}>Retry</button></p>}
    {!mfaVerified && <p>Verify with your authenticator to view vendor metrics.</p>}
    {current && <Metrics rows={[
      {label:'Total vendors',value:Object.values(current.vendor_statuses).reduce((total,count)=>total+count,0),to:root},
      {label:'Vendor approvals to review',value:current.approval_queue.pending_verification+current.approval_queue.under_review,to:shortcuts.approvals},
      {label:'Datasets pending review',value:current.datasets.submitted+current.datasets.under_review,to:shortcuts.datasets},
      {label:'Pending settlements',value:current.settlement_pending,to:shortcuts.pending},
    ]} />}
  </section>
}

const money = (paise: string | null) => paise === null ? 'Unavailable' : invoiceMoney(paise)

function CurrentDashboard({ data }: { data: VendorDashboard }) {
  const { current: c, settlements: s } = data
  return <section className="vendor-dashboard-section" aria-labelledby="vendor-dashboard-current">
    <h2 id="vendor-dashboard-current">Current operations</h2>
    <p className="vendor-dashboard-caption">As of {asOf.format(new Date(data.as_of))} (IST). The activity dates do not change these counts.</p>
    <div className="vendor-dashboard-grid">
      <Panel title="Vendor accounts">
        <Metrics rows={[
          {label:'Total vendors',value:Object.values(c.vendor_statuses).reduce((total,count)=>total+count,0),to:root},
          {label:'Approved vendors',value:c.vendor_statuses.approved ?? 0,to:`${root}?status=approved`},
          {label:'Suspended vendors',value:c.vendor_statuses.suspended ?? 0,to:`${root}?status=suspended`},
          {label:'Pending verification',value:c.approval_queue.pending_verification,to:`${shortcuts.approvals}?status=pending_verification`},
          {label:'Approvals under review',value:c.approval_queue.under_review,to:`${shortcuts.approvals}?status=under_review`},
          {label:'Category requests awaiting review',value:c.category_review,to:shortcuts.categories},
        ]} />
        <Bars rows={Object.entries(c.vendor_statuses).map(([status,value])=>({label:vendorStatusLabels[status as VendorStatus] ?? status,value}))}
          empty="No vendor accounts." />
      </Panel>
      <Panel title="Product dataset review">
        <Metrics rows={[
          {label:'Datasets pending review',value:c.datasets.submitted+c.datasets.under_review,to:shortcuts.datasets},
          {label:'Submitted datasets',value:c.datasets.submitted,to:`${root}/products?status=submitted`},
          {label:'Datasets under review',value:c.datasets.under_review,to:`${root}/products?status=under_review`},
        ]} />
      </Panel>
      <Panel title="Catalogue assignments and inventory" to={shortcuts.assignments}>
        <Metrics rows={[
          {label:'Active assignments',value:c.assignments.active,to:shortcuts.assignments},
          {label:'Awaiting stock confirmation',value:c.assignments.pending_confirmation},
          {label:'Price proposals',value:c.assignments.price_proposals},
          {label:'Unavailable variants',value:c.assignments.unavailable_variants,basis:'Confirmed assignments · on hand less reserved'},
        ]} />
      </Panel>
      <Panel title="Order fulfilment" to={`${root}/orders`}>
        <Metrics rows={[
          {label:'Awaiting acceptance',value:c.fulfilments.new},
          {label:'Preparing fulfilments',value:c.fulfilments.preparing},
          {label:'Ready for pickup',value:c.fulfilments.ready_for_pickup},
        ]} />
      </Panel>
      <Panel title="Commercial quotations">
        <Metrics rows={[
          {label:'Awaiting Admin response',value:c.quote_admin_response,to:shortcuts.quotes},
          {label:'Awaiting Vendor response',value:c.quote_vendor_response,to:`${root}/quotations?tab=awaiting_vendor_response`},
        ]} />
      </Panel>
      <Panel title="Custom Studio" to="/admin/custom-studio/production">
        <Metrics rows={[{label:'Released production work',value:c.released_studio_work}]} />
      </Panel>
      <Panel title="Shipping and returns" to={`${root}/shipping`}>
        <Metrics rows={[
          {label:'Pickups scheduled',value:c.shipping.scheduled},
          {label:'Collected, awaiting inspection',value:c.shipping.collected_for_inspection},
          {label:'Parcels dispatched or in transit',value:c.shipping.in_transit},
          {label:'Active vendor return cases',value:c.open_returns},
        ]} />
        <Link className="admin-vendor-table-link" to={`${root}/returns`}>Open returns workspace</Link>
      </Panel>
      <Panel title="Supplier invoices">
        <Metrics rows={[{label:'Invoices awaiting verification',value:c.invoice_review,to:shortcuts.invoices}]} />
      </Panel>
      <Panel title="Support tickets">
        <Metrics rows={[{label:'Open support tickets',value:c.support_open,to:shortcuts.support}]} />
      </Panel>
    </div>
    <Panel title="Payments and settlements" to={`${root}/settlements`}>
      <p className="vendor-dashboard-caption">INR across all statement cycles. Deductions, payments and balances describe different parts of the same settlement lifecycle.</p>
      <Metrics rows={[
        {label:'Pending settlements',value:c.settlement_pending,to:shortcuts.pending},
        {label:'Disputed settlements',value:c.settlement_disputed,to:shortcuts.disputed},
        {label:'Eligible unposted earnings',value:money(s.eligible_paise),to:`${root}/settlements/new`},
        {label:'Net payable across statements',value:money(s.payable_paise)},
        {label:'Awaiting payment',value:money(s.awaiting_paise),basis:'Pending and failed statements'},
        {label:'Processing payments',value:money(s.processing_paise),to:`${root}/settlements?status=processing`},
        {label:'Outstanding balance',value:money(s.outstanding_paise),basis:'Excludes unposted earnings'},
        {label:'Disputed balance',value:money(s.disputed_paise),to:shortcuts.disputed},
        {label:'Recorded deductions',value:money(s.deductions_paise),basis:'Statement deduction fields'},
        {label:'Confirmed external payments',value:money(s.confirmed_paise==='0' && s.historical_confirmations>0 ? null : s.confirmed_paise),basis:'Exact confirmations only'},
        {label:'Historical confirmations without an exact amount',value:s.historical_confirmations},
      ]} />
    </Panel>
  </section>
}

function PeriodDashboard({ data }: { data: VendorDashboard }) {
  const p = data.period
  return <section className="vendor-dashboard-section" aria-labelledby="vendor-dashboard-period">
    <h2 id="vendor-dashboard-period">Activity in selected dates</h2>
    <p className="vendor-dashboard-caption">{vendorDate(data.start_day)} – {vendorDate(data.end_day)} (IST)</p>
    <div className="vendor-dashboard-grid">
      <Panel title="Operational activity">
        <Metrics rows={[
          {label:'New vendor registrations',value:p.registrations,to:`${root}?from=${data.start_day}&to=${data.end_day}`,basis:'Registered in this period'},
          {label:'Fulfilments created',value:p.fulfilments_created,basis:'Work order creation'},
          {label:'Deliveries completed',value:p.deliveries_completed,basis:'Fulfilment delivery timestamp'},
          {label:'Return cases opened',value:p.returns_opened,basis:'Vendor case creation'},
        ]} />
        <p className="vendor-dashboard-caption">Registrations by day · up to 14 most recent days with registrations</p>
        <Bars rows={data.registrations_by_day.slice(-14).map(day=>({label:vendorDate(day.day),value:day.total}))}
          empty="No registrations in this period." />
      </Panel>
      <Panel title="Financial activity (INR)" to="/admin/payments">
        <Metrics rows={[
          {label:'Gross storefront receipts',value:money(p.retail_receipts_paise),basis:'Captured payment records created in this period'},
          {label:'Historical supplier line value',value:money(p.supplier_line_value_paise),basis:'Agreed supply price × quantity on fulfilments created in this period'},
          {label:'Recorded vendor earnings',value:money(p.recorded_earnings_paise),basis:'Catalogue earning ledger date'},
          {label:'Authorized ledger adjustments',value:money(p.authorized_adjustments_paise),basis:'Signed return, refund and tax entries by ledger date'},
          {label:'Approved supplier invoice claims',value:money(p.approved_invoice_claims_paise),basis:'Approved invoice version’s invoice date'},
          {label:'Vendor payments recorded',value:money(p.payments_recorded_paise),basis:'Exact external amounts by confirmation recording time'},
          {label:'Exact payment confirmations',value:p.payment_confirmations},
        ]} />
        <Link className="admin-vendor-table-link" to="/admin/reports">Open contribution margin report</Link>
      </Panel>
    </div>
    <Panel title="Recent activity"><Activity rows={data.activity} /></Panel>
  </section>
}

export default function VendorOverview({ report = false }: { report?: boolean }) {
  const { from, setFrom, to, setTo, validRange, query } = useVendorOverview()
  const data = query.data
  return <>
    <VendorHeading title={report?'Vendor Reports':'Vendor Overview'}>
      <div className="admin-date-range">
        <label>From <input type="date" value={from} max={to} onChange={event=>setFrom(event.target.value)} /></label>
        <label>To <input type="date" value={to} min={from} onChange={event=>setTo(event.target.value)} /></label>
        <VendorRefresh refresh={()=>void query.refetch()} fetching={query.isFetching || !validRange} />
      </div>
    </VendorHeading>
    {!validRange && <p className="admin-error" role="alert">Choose a valid date range of up to 366 days.</p>}
    {query.isError && <p className="admin-error" role="alert">Vendor dashboard data is unavailable. {query.error.message}</p>}
    {query.isLoading && <VendorLoading />}
    {data && <>
      <section className="vendor-dashboard-section" aria-labelledby="vendor-dashboard-attention">
        <h2 id="vendor-dashboard-attention">Actions requiring attention</h2>
        <Metrics rows={[
          {label:'Vendor approvals',value:data.current.approval_queue.pending_verification+data.current.approval_queue.under_review,to:shortcuts.approvals},
          {label:'Dataset review queue',value:data.current.datasets.submitted+data.current.datasets.under_review,to:shortcuts.datasets},
          {label:'Settlement disputes',value:data.current.settlement_disputed,to:shortcuts.disputed},
        ]} />
      </section>
      <CurrentDashboard data={data} />
      <PeriodDashboard data={data} />
    </>}
  </>
}

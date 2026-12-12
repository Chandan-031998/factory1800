import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { ArrowRight, CircleCheck, ClipboardCheck, Clock, Package, ShoppingBag, Store, Wallet } from 'lucide-react'
import { Link } from 'react-router-dom'
import { useAuth } from '../../../context/AuthContext'
import { hasAdminMfa } from '../../../lib/adminMfa'
import { vendorAdmin, vendorQueryKey, vendorStatusLabels, type VendorStatus } from '../../../services/vendorAdmin'
import {
  VendorEmpty, VendorHeading, VendorLoading, VendorRefresh, VendorStatusBadge, VendorTable,
} from './shared'
import { vendorDate, vendorDateBoundary, vendorDateInput, vendorMoney } from './format'

const overviewPath = '/admin/vendors/dashboard'
const allPath = '/admin/vendors'
const approvalsPath = '/admin/vendors/approvals'

function useVendorOverview(enabled = true) {
  const [from, setFrom] = useState(() => vendorDateInput(new Date(Date.now()-29*86_400_000)))
  const [to, setTo] = useState(() => vendorDateInput(new Date()))
  const validRange = Boolean(from && to && from<=to)
  const query = useQuery({
    queryKey: [...vendorQueryKey, 'overview', from, to],
    queryFn: () => vendorAdmin.overview(vendorDateBoundary(from)!,vendorDateBoundary(to,true)!),
    enabled: enabled && validRange,
    retry: false,
  })
  return { from, setFrom, to, setTo, validRange, query }
}

function Metric({ icon: Icon, label, value, to }: {
  icon: typeof Store; label: string; value: number | string; to?: string
}) {
  const body = <><span className="admin-metric-icon"><Icon aria-hidden="true" /></span><div><span>{label}</span><strong>{typeof value==='number'?value.toLocaleString('en-IN'):value}</strong></div></>
  return to ? <Link className="admin-metric admin-vendor-card-link" to={to}>{body}</Link> : <div className="admin-metric">{body}</div>
}

function Bars({ rows, empty }: { rows: { label: string; value: number }[]; empty: string }) {
  const max = Math.max(1,...rows.map(row=>row.value))
  return rows.length ? <div className="admin-bars">{rows.map(row=><div className="admin-bar" key={row.label}>
    <span>{row.label}</span><i aria-hidden="true"><span style={{width:`${row.value/max*100}%`}} /></i><b>{row.value}</b>
  </div>)}</div> : <VendorEmpty>{empty}</VendorEmpty>
}

export function CompactVendorOverview() {
  const { session } = useAuth()
  const mfaVerified = hasAdminMfa(session)
  const { query } = useVendorOverview(mfaVerified)
  const data = mfaVerified ? query.data : undefined
  return <section className="admin-panel admin-vendor-panel">
    <header><h2>Vendor Overview</h2><Link className="admin-vendor-table-link" to={overviewPath}>View Vendor Management <ArrowRight size={13} /></Link></header>
    {query.isLoading && <VendorLoading />}
    {mfaVerified && query.isError && <p className="admin-error" role="status">Vendor metrics unavailable. <button type="button" onClick={()=>void query.refetch()}>Retry</button></p>}
    {!mfaVerified && <p>Verify with your authenticator to view vendor metrics.</p>}
    {data && <div className="admin-metrics admin-vendor-metrics">
      <Metric icon={Store} label="Total vendors" value={Object.values(data.statuses).reduce((sum,count)=>sum+count,0)} to={allPath} />
      <Metric icon={ClipboardCheck} label="Pending vendor approvals" value={data.pending} to={approvalsPath} />
      <Metric icon={Package} label="Products pending approval" value={data.pending_products} to="/admin/vendors/products?q=submitted" />
      <Metric icon={Wallet} label="Pending vendor settlements" value={data.pending_settlements} to="/admin/vendors/settlements?q=pending" />
    </div>}
  </section>
}

export default function VendorOverview({ report = false }: { report?: boolean }) {
  const { from, setFrom, to, setTo, validRange, query } = useVendorOverview()
  const data = query.data
  return <>
    <VendorHeading title={report?"Vendor Reports":"Vendor Overview"}>
      <div className="admin-date-range">
        <label>From <input type="date" value={from} max={to} onChange={event=>setFrom(event.target.value)} /></label>
        <label>To <input type="date" value={to} min={from} onChange={event=>setTo(event.target.value)} /></label>
        <VendorRefresh refresh={()=>void query.refetch()} fetching={query.isFetching || !validRange} />
      </div>
    </VendorHeading>
    {!validRange && <p className="admin-error" role="alert">Choose a valid date range.</p>}
    {query.isError && <p className="admin-error" role="alert">{query.error.message}</p>}
    {query.isLoading && <VendorLoading />}
    {data && <>
      <div className="admin-metrics admin-vendor-metrics">
        <Metric icon={Store} label="Total vendors" value={Object.values(data.statuses).reduce((sum,count)=>sum+count,0)} to={allPath} />
        <Metric icon={CircleCheck} label="Approved vendors" value={data.statuses.approved??0} to={allPath+'?status=approved'} />
        <Metric icon={ClipboardCheck} label="Pending verification" value={data.statuses.pending_verification??0} to={approvalsPath+'?status=pending_verification'} />
        <Metric icon={Clock} label="Under review" value={data.statuses.under_review??0} to={approvalsPath+'?status=under_review'} />
        <Metric icon={Store} label="Rejected vendors" value={data.statuses.rejected??0} to={allPath+'?status=rejected'} />
        <Metric icon={Store} label="Suspended vendors" value={data.statuses.suspended??0} to={allPath+'?status=suspended'} />
        <Metric icon={Package} label="Vendor products" value={data.products} to="/admin/vendors/products" />
        <Metric icon={ClipboardCheck} label="Products pending approval" value={data.pending_products} to="/admin/vendors/products?q=submitted" />
        <Metric icon={ShoppingBag} label="Vendor orders in date range" value={data.orders} to="/admin/vendors/orders" />
        <Metric icon={Wallet} label="Vendor sales in date range" value={data.sales.map(sale=>vendorMoney(sale.amount,sale.currency)).join(', ') || '—'} />
        <Metric icon={Wallet} label="Recorded commission in date range" value={data.commission.map(item=>vendorMoney(item.amount,item.currency)).join(', ') || '—'} />
        <Metric icon={ClipboardCheck} label="Open vendor return cases" value={data.open_returns} to="/admin/vendors/returns" />
        <Metric icon={Wallet} label="Disputed settlements" value={data.disputed_settlements} to="/admin/vendors/settlements?q=disputed" />
        <Metric icon={Wallet} label="Pending settlements" value={data.pending_settlements} to="/admin/vendors/settlements?q=pending" />
      </div>
      <div className="admin-dashboard-grid admin-vendor-recent">
        <section className="admin-panel"><header><h2>Vendor status</h2></header>
          <Bars rows={Object.entries(data.statuses).map(([status,count])=>({ label: vendorStatusLabels[status as VendorStatus], value: count }))} empty="No vendors have registered." />
        </section>
        <section className="admin-panel"><header><h2>Category selections</h2></header>
          <Bars rows={data.category_counts.map(item=>({label:item.name,value:item.total}))} empty="No vendor categories have been selected." />
        </section>
        <section className="admin-panel"><header><h2>Registrations in date range</h2></header>
          <Bars rows={data.registrations.slice(-15).map(item=>({label:vendorDate(item.day),value:item.total}))} empty="No registrations in this date range." />
        </section>
        <section className="admin-panel"><header><h2>Recently registered</h2><Link to={allPath}>View all <ArrowRight /></Link></header>
          {data.recent.length ? <VendorTable columns={['Vendor','Status','Registered']}>
            {data.recent.map(vendor=><tr key={vendor.id}>
              <td><Link className="admin-vendor-table-link" to={`/admin/vendors/${vendor.id}`}>{vendor.store_name}</Link></td>
              <td><VendorStatusBadge status={vendor.status} /></td><td>{vendorDate(vendor.created_at)}</td>
            </tr>)}
          </VendorTable> : <VendorEmpty>No vendors registered in this date range.</VendorEmpty>}
        </section>
        <section className="admin-panel"><header><h2>Top vendors by sales</h2></header>
          {data.top_stores.length?<VendorTable columns={['Vendor','Sales']}>{data.top_stores.map(vendor=>
            <tr key={`${vendor.id}-${vendor.currency}`}><td><Link className="admin-vendor-table-link" to={`/admin/vendors/${vendor.id}`}>{vendor.store_name}</Link></td>
              <td>{vendorMoney(vendor.amount,vendor.currency)}</td></tr>)}</VendorTable>:<VendorEmpty>No recognised vendor sales in this date range.</VendorEmpty>}
        </section>
        <section className="admin-panel"><header><h2>Recent product submissions</h2><Link to="/admin/vendors/products">View all <ArrowRight /></Link></header>
          {data.recent_submissions.length?<VendorTable columns={['Product','Status','Submitted']}>{data.recent_submissions.map(product=>
            <tr key={product.id}><td><Link className="admin-vendor-table-link" to={`/admin/vendors/products/${product.id}`}>{product.name}</Link></td>
              <td><VendorStatusBadge status={product.status} /></td><td>{vendorDate(product.submitted_at)}</td></tr>)}</VendorTable>
            :<VendorEmpty>No products submitted in this date range.</VendorEmpty>}
        </section>
        <section className="admin-panel"><header><h2>Recent administrative activity</h2></header>
          {data.recent_activity.length?<VendorTable columns={['Action','Recorded']}>{data.recent_activity.map(entry=>
            <tr key={entry.id}><td>{entry.vendor_id?<Link className="admin-vendor-table-link" to={`/admin/vendors/${entry.vendor_id}?tab=activity`}>{entry.action.replace(/^vendor\./,'').replaceAll('_',' ')}</Link>:entry.action}</td>
              <td>{vendorDate(entry.created_at)}</td></tr>)}</VendorTable>
            :<VendorEmpty>No vendor review activity in this date range.</VendorEmpty>}
        </section>
      </div>
    </>}
  </>
}

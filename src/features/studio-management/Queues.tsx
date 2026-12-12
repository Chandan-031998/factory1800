import { useState, type FormEvent } from 'react'
import { Link } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import { Download, Search } from 'lucide-react'
import { managementKey, managementPath, statusLabels, studioManagement, type Filters, type Metric, type Queue, type RequestRow, type Series } from './api'
import { AdminHeader, AdminSection, ErrorText, RequestLink, Status } from './shared'
import { budget, csv, dateLabel, money } from './format'
import { useTask } from './useTask'
import './management.css'

const headings: Record<Queue, string> = {
  requests: 'Customisation Requests', quotations: 'Quotations', designs: 'Design Approvals', production: 'Production Orders',
}
const metrics: [Metric, string][] = [
  ['total_requests', 'Total requests'], ['new_requests', 'New requests'], ['under_review', 'Under review'],
  ['pending_quotations', 'Pending quotations'], ['accepted_quotations', 'Accepted quotations'], ['pending_design_approvals', 'Pending design approvals'],
  ['confirmed_orders', 'Confirmed orders'], ['in_production', 'In production'], ['completed_orders', 'Completed orders'], ['cancelled_orders', 'Cancelled orders'],
  ['accepted_value', 'Accepted quotation value'], ['acceptance_rate', 'Quotation acceptance rate'],
]
function Chart({ rows }: { rows: Series[] }) {
  const max = Math.max(...rows.map(({ value }) => value), 1)
  return rows.length ? <ul className="studio-management-chart">{rows.map(({ label, value }) => <li key={label}>
    <span>{label}</span><meter value={value} min={0} max={max} aria-label={`${label}, ${value} requests`} /><strong>{value}</strong>
  </li>)}</ul> : <p>No submissions yet.</p>
}
function RequestSummary({ rows }: { rows: RequestRow[] }) {
  return rows.length ? <ul className="studio-management-recent">{rows.map((row) => <li key={row.id}>
    <div><RequestLink id={row.id}>{row.reference}</RequestLink><span>{row.product_name}</span></div><Status value={row.status}/>
  </li>)}</ul> : <p>No requests to show.</p>
}
export function StudioAdminOverview() {
  const overview = useQuery({ queryKey: [...managementKey, 'overview'], queryFn: studioManagement.overview })
  return <>
    <AdminHeader title="Custom Studio"><Link className="admin-button primary" to={`${managementPath}/requests`}>View requests</Link></AdminHeader>
    <ErrorText error={overview.error} />
    {overview.isLoading && <p role="status">Loading Custom Studio metrics…</p>}
    {overview.data && <>
      <div className="studio-metric-grid">{metrics.map(([key, label]) => <article className="admin-panel studio-metric" key={key}>
        <span>{label}</span><strong>{key === 'accepted_value' ? money(overview.data.metrics[key])
          : key === 'acceptance_rate' ? `${overview.data.metrics[key]}%` : overview.data.metrics[key]}</strong>
      </article>)}</div>
      <div className="studio-management-columns">
        <AdminSection title="Monthly request trends"><Chart rows={overview.data.trends}/></AdminSection>
        <AdminSection title="Category demand"><Chart rows={overview.data.demand}/></AdminSection>
        <AdminSection title="Recent requests"><RequestSummary rows={overview.data.recent}/></AdminSection>
        <AdminSection title="Pending administrative actions"><RequestSummary rows={overview.data.actions}/></AdminSection>
      </div>
    </>}
  </>
}
const pageSize = 25
export function StudioAdminQueue({ queue }: { queue: Queue }) {
  const [filters, setFilters] = useState<Filters>({ queue })
  const [page, setPage] = useState(0)
  const { busy, error, run } = useTask()
  const categories = useQuery({ queryKey: [...managementKey, 'categories'], queryFn: studioManagement.categories })
  const requests = useQuery({
    queryKey: [...managementKey, 'requests', filters, page],
    queryFn: () => studioManagement.requests({ ...filters, offset: page * pageSize, limit: pageSize }),
  })
  function apply(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const form = new FormData(event.currentTarget)
    const read = (key: string) => String(form.get(key) ?? '')
    setPage(0)
    setFilters({ queue, q: read('q'), category: read('category'), status: read('status'), from: read('from'), to: read('to'), sort: read('sort') })
  }
  async function exportRequests() {
    const all: RequestRow[] = []
    for (let offset = 0; ; offset += 200) {
      const response = await studioManagement.requests({ ...filters, offset, limit: 200 })
      all.push(...response.rows)
      if (all.length >= response.total || response.rows.length < 200 || offset >= 100000) break
    }
    csv(`custom-studio-${queue}.csv`, [
      ['Request ID','Customer','Email','Product','Category','Quantity','Minimum budget (INR)','Maximum budget (INR)','Required delivery','Submitted','Status','Quotation','Quote value (INR)','Design version'],
      ...all.map((x) => [x.reference,x.contact_name,x.contact_email,x.product_name,x.category_label,x.quantity,
        x.min_budget_paise == null ? '' : x.min_budget_paise/100,x.max_budget_paise == null ? '' : x.max_budget_paise/100,
        x.delivery_date,x.submitted_at,statusLabels[x.status],x.quotation_number,x.quotation_total == null ? '' : x.quotation_total/100,x.design_version]),
    ])
  }
  const total = requests.data?.total ?? 0
  return <>
    <AdminHeader title={headings[queue]}>
      <button type="button" className="admin-button" disabled={!total || busy} onClick={() => void run(exportRequests)}><Download size={16}/> Export CSV</button>
    </AdminHeader>
    <form className="admin-panel studio-management-filters" onSubmit={apply}>
      <label>Search<input name="q" type="search" maxLength={120} placeholder="Request, customer, product or quote"/></label>
      <label>Category<select name="category"><option value="">All categories</option>{categories.data?.map((x) => <option key={x.id} value={x.id}>{x.label}</option>)}</select></label>
      <label>Status<select name="status"><option value="">All statuses</option>{Object.entries(statusLabels).filter(([key]) => key !== 'draft').map(([key, label]) =>
        <option key={key} value={key}>{label}</option>)}</select></label>
      <label>Submitted from<input name="from" type="date"/></label>
      <label>Submitted to<input name="to" type="date"/></label>
      <label>Sort by<select name="sort"><option value="newest">Newest first</option><option value="oldest">Oldest first</option><option value="delivery">Required delivery date</option></select></label>
      <button type="submit" className="admin-button primary"><Search size={16}/> Apply filters</button>
    </form>
    <ErrorText error={error ?? requests.error ?? categories.error}/>
    {requests.isLoading ? <p role="status">Loading {headings[queue].toLowerCase()}…</p> : requests.data && (
      total === 0 ? <div className="admin-panel studio-management-empty">No records match these filters.</div> :
        <div className="admin-table-wrap"><table className="admin-table">
          <thead><tr>{['Request ID','Customer','Product','Category','Quantity','Expected budget','Required delivery','Submitted','Status',
            ...(queue === 'quotations' ? ['Latest quotation'] : queue === 'designs' ? ['Latest design'] : []),'Actions'].map((name) => <th key={name}>{name}</th>)}</tr></thead>
          <tbody>{requests.data.rows.map((x) => <tr key={x.id}>
            <td><RequestLink id={x.id} section={queue==='requests'?undefined:queue}>{x.reference}</RequestLink></td><td>{x.contact_name}</td><td>{x.product_name}</td><td>{x.category_label}</td>
            <td>{x.quantity}</td><td>{budget(x.min_budget_paise,x.max_budget_paise)}</td><td>{dateLabel(x.delivery_date)}</td>
            <td>{dateLabel(x.submitted_at)}</td><td><Status value={x.status}/></td>
            {queue === 'quotations' && <td>{x.quotation_number ?? '—'} · {money(x.quotation_total)}{x.quotation_status && <small><Status value={x.quotation_status}/></small>}</td>}
            {queue === 'designs' && <td>{x.design_version ? `Version ${x.design_version}` : 'Preparing'}</td>}
            <td><RequestLink id={x.id} section={queue==='requests'?undefined:queue}>View details</RequestLink></td>
          </tr>)}</tbody>
        </table></div>
    )}
    {total > 0 && <div className="studio-management-pagination">
      <span>{total} records · Page {page + 1} of {Math.ceil(total / pageSize)}</span>
      <button type="button" className="admin-button" disabled={page === 0 || requests.isFetching} onClick={() => setPage(page - 1)}>Previous</button>
      <button type="button" className="admin-button" disabled={(page + 1) * pageSize >= total || requests.isFetching} onClick={() => setPage(page + 1)}>Next</button>
    </div>}
  </>
}

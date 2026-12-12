import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { Download, Search } from 'lucide-react'
import { Link, useSearchParams } from 'react-router-dom'
import { vendorAdmin, vendorQueryKey, vendorStatusLabels, type VendorListRow } from '../../../services/vendorAdmin'
import {
  VendorEmpty, VendorHeading, VendorLoading, VendorLogo, VendorPager, VendorRefresh, VendorStatusBadge,
  VendorTable,
} from './shared'
import { vendorDate, vendorDateBoundary, vendorMoney } from './format'

const statusTabs = ['', 'pending_verification', 'under_review', 'approved', 'rejected', 'suspended', 'draft'] as const
const columns = ['Store / Vendor ID', 'Contact', 'Business', 'Categories', 'Registered', 'Status', 'Products', 'Orders', 'Vendor earnings', 'Actions']
const approvalColumns = ['Vendor', 'Business', 'Registered', 'Submitted', 'Onboarding', 'Documents', 'Categories', 'Status', 'Outstanding checks', 'Actions']

function exportRows(rows: VendorListRow[], excel: boolean) {
  const data = [
    ['Vendor ID','Store','Owner','Business','Business type','Email','Phone','Categories','Registered','Status','Products','Orders','Vendor earnings'],
    ...rows.map(row => [
      row.id,row.store_name,row.owner_name??'',row.business_name,row.business_type??'',row.business_email??'',row.business_phone??'',
      row.categories.join(', '),row.created_at,vendorStatusLabels[row.status],row.products,row.orders,
      row.earnings.map(({ currency, amount })=>vendorMoney(amount,currency)).join(', '),
    ]),
  ]
  const escapeXml = (value: string) => Array.from(value).filter(char => {
    const code = char.codePointAt(0)!
    return code===9 || code===10 || code===13 || (code>=32 && code!==0xfffe && code!==0xffff)
  }).join('').replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;')
  const contents = excel
    ? '<?xml version="1.0"?><?mso-application progid="Excel.Sheet"?>' +
      '<Workbook xmlns="urn:schemas-microsoft-com:office:spreadsheet" xmlns:ss="urn:schemas-microsoft-com:office:spreadsheet">' +
      '<Worksheet ss:Name="Vendors"><Table>' +
      data.map(row => `<Row>${row.map(value => `<Cell><Data ss:Type="${typeof value==='number'?'Number':'String'}">${escapeXml(String(value))}</Data></Cell>`).join('')}</Row>`).join('') +
      '</Table></Worksheet></Workbook>'
    : '\uFEFF' + data.map(row => row.map(value => {
      const text = String(value)
      const safe = typeof value === 'string' && /^[\s\uFEFF]*[=+@-]/.test(text) ? "'" + text : text
      return `"${safe.replaceAll('"','""')}"`
    }).join(',')).join('\r\n')
  const url = URL.createObjectURL(new Blob([contents], { type: excel ? 'application/xml' : 'text/csv;charset=utf-8' }))
  const link = document.createElement('a')
  link.href = url
  link.download = excel ? 'factory1800-vendors.xml' : 'factory1800-vendors.csv'
  link.click()
  window.setTimeout(() => URL.revokeObjectURL(url), 1_000)
}

export default function VendorDirectory({ reviewQueue = false }: { reviewQueue?: boolean }) {
  const [params, setParams] = useSearchParams()
  const [search, setSearch] = useState(params.get('q') ?? '')
  const [exporting, setExporting] = useState(false)
  const [exportError, setExportError] = useState('')
  const parsedPage = Number(params.get('page') ?? '1')
  const page = Number.isInteger(parsedPage) && parsedPage >= 1 && parsedPage <= 100_000 ? parsedPage : 1
  const from = params.get('from') ?? ''
  const to = params.get('to') ?? ''
  const validDay = (value: string) => /^\d{4}-\d{2}-\d{2}$/.test(value) && Number.isFinite(new Date(value).valueOf())
  const status = params.get('status') ?? ''
  const filters = {
    q: (params.get('q') ?? '').slice(0,120),
    wanted_status: status || null,
    category: params.get('category') || null,
    business_kind: params.get('business') || null,
    registered_from: validDay(from) ? vendorDateBoundary(from) : null,
    registered_to: validDay(to) ? vendorDateBoundary(to,true) : null,
    sort_by: params.get('sort') ?? 'newest',
    review_queue: reviewQueue,
  }
  const categories = useQuery({ queryKey: [...vendorQueryKey, 'categories'], queryFn: vendorAdmin.categories, enabled: !reviewQueue })
  const query = useQuery({
    queryKey: [...vendorQueryKey, 'list', filters, page],
    queryFn: () => vendorAdmin.list({ ...filters, page_number: page }),
    retry: false,
  })

  function change(key: string, value: string) {
    const next = new URLSearchParams(params)
    if (value) next.set(key, value)
    else next.delete(key)
    if (key !== 'page') next.delete('page')
    setParams(next)
  }

  async function download(excel: boolean) {
    setExportError('')
    setExporting(true)
    try {
      const rows: VendorListRow[] = []
      let batch = 1
      while (true) {
        const result = await vendorAdmin.list({ ...filters, page_size: 100, page_number: batch })
        rows.push(...result.rows)
        if (!result.rows.length || batch * 100 >= result.count) break
        batch += 1
      }
      exportRows(rows, excel)
    } catch (error) {
      setExportError(error instanceof Error ? error.message : 'Export failed.')
    } finally {
      setExporting(false)
    }
  }

  return <>
    <VendorHeading title={reviewQueue ? 'Pending Approvals' : 'All Vendors'}>
      <div className="admin-actions">
        <VendorRefresh refresh={()=>void query.refetch()} fetching={query.isFetching} />
        {!reviewQueue && <>
          <button type="button" className="admin-button" onClick={()=>void download(false)} disabled={exporting || !query.data?.count}><Download /> CSV</button>
          <button type="button" className="admin-button" onClick={()=>void download(true)} disabled={exporting || !query.data?.count}><Download /> Excel</button>
        </>}
      </div>
    </VendorHeading>
    {!reviewQueue && <nav className="admin-form-tabs" aria-label="Vendor status">
      {statusTabs.map(value => <button type="button" key={value} className={status===value?'active':undefined} aria-pressed={status===value}
        onClick={()=>change('status',value)}>{value ? vendorStatusLabels[value] : 'All Vendors'}</button>)}
    </nav>}
    <div className="admin-toolbar">
      <form className="admin-vendor-actions" onSubmit={event=>{event.preventDefault();change('q',search.trim())}}>
        <input aria-label="Search vendors" placeholder="Search vendors" maxLength={120} value={search} onChange={event=>setSearch(event.target.value)} />
        <button className="admin-button" type="submit"><Search /> Search</button>
      </form>
      {!reviewQueue && <>
        <select aria-label="Category" value={filters.category??''} onChange={event=>change('category',event.target.value)}>
          <option value="">All categories</option>
          {categories.data?.map(category=><option value={category.id} key={category.id}>{category.name}</option>)}
        </select>
        <select aria-label="Business type" value={filters.business_kind??''} onChange={event=>change('business',event.target.value)}>
          <option value="">All business types</option>
          {query.data?.business_types.map(kind=><option key={kind}>{kind}</option>)}
        </select>
        <label>Registered from <input type="date" value={from} onChange={event=>change('from',event.target.value)} /></label>
        <label>To <input type="date" value={to} onChange={event=>change('to',event.target.value)} /></label>
      </>}
      <select aria-label="Sort vendors" value={filters.sort_by} onChange={event=>change('sort',event.target.value)}>
        <option value="newest">Newest registration</option><option value="oldest">Oldest registration</option><option value="store">Store name</option>
      </select>
    </div>
    {exportError && <p className="admin-error" role="alert">{exportError}</p>}
    {categories.isError && <p className="admin-error" role="alert">Category filters could not be loaded.</p>}
    {query.isLoading && <VendorLoading />}
    {query.isError && <p className="admin-error" role="alert">{query.error.message}</p>}
    {query.data && <>
      {query.data.rows.length ? <VendorTable columns={reviewQueue ? approvalColumns : columns}>
        {query.data.rows.map(row => <tr key={row.id}>
          <td><div className="admin-vendor-actions"><VendorLogo url={row.logo_url} /><div>
            <Link className="admin-vendor-table-link" to={`/admin/vendors/${row.id}`}>{row.store_name}</Link>
            <div>{reviewQueue ? row.owner_name ?? '—' : row.id}</div>
          </div></div></td>
          {!reviewQueue && <td>{row.owner_name??'—'}<div>{row.business_email}</div><div>{row.business_phone}</div></td>}
          <td>{row.business_name}<div>{row.business_type}</div></td>
          {!reviewQueue && <td>{row.categories.join(', ') || '—'}</td>}
          <td>{vendorDate(row.created_at)}</td>
          {reviewQueue && <>
            <td>{vendorDate(row.submitted_at)}</td>
            <td>{row.onboarding_completed ? 'Submitted' : `Step ${row.onboarding_step} of 7`}</td>
            <td>{row.document_count}</td>
            <td>{row.categories.join(', ') || '—'}</td>
          </>}
          <td><VendorStatusBadge status={row.status} /></td>
          {reviewQueue ? <td>{row.requirements?.length
            ? <ul className="admin-vendor-requirements">{row.requirements.map(item => <li key={item}>{item}</li>)}</ul>
            : 'Evidence checks complete'}</td> : <>
            <td>{row.products}</td><td>{row.orders}</td><td>{row.earnings.map(item=>vendorMoney(item.amount,item.currency)).join(', ') || '—'}</td>
          </>}
          <td><Link className="admin-button" to={`/admin/vendors/${row.id}`}>{reviewQueue ? 'Review vendor' : 'View vendor'}</Link></td>
        </tr>)}
      </VendorTable> : <VendorEmpty>{reviewQueue ? 'No submitted vendors match this search.' : 'No vendors match these filters.'}</VendorEmpty>}
      <VendorPager page={page} total={query.data.count} change={value=>change('page',String(value))} />
    </>}
  </>
}

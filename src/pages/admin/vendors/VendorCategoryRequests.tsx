import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { Link, useSearchParams } from 'react-router-dom'
import { vendorAdmin, vendorQueryKey } from '../../../services/vendorAdmin'
import { categoryTabs, vendorVerification, type CategoryTab } from '../../../services/vendorVerification'
import { vendorDate, vendorPage } from './format'
import { VendorEmpty, VendorHeading, VendorLoading, VendorPager, VendorRefresh, VendorStatusBadge, VendorTable } from './shared'

export default function VendorCategoryRequests() {
  const [params, setParams] = useSearchParams()
  const [vendorSearch, setVendorSearch] = useState('')
  const filter = params.get('status') ?? 'all'
  const tab = Object.hasOwn(categoryTabs, filter) ? filter as CategoryTab : 'all'
  const supplier = params.get('vendor')
  const parent = params.get('category') ?? ''
  const child = params.get('subcategory') ?? ''
  const page = vendorPage(params.get('page'))
  const filters = {
    supplier, category: (child || parent) || null, status_filter: tab === 'all' ? null : tab,
    search: params.get('q') ?? '', from_date: params.get('from'), to_date: params.get('to'), page_number: page,
  }
  const datesValid = !filters.from_date || !filters.to_date || filters.from_date <= filters.to_date
  const requests = useQuery({
    queryKey: [...vendorQueryKey, 'category-requests', filters], queryFn: () => vendorVerification.requests(filters), enabled: datesValid, retry: false,
  })
  const taxonomy = useQuery({ queryKey: [...vendorQueryKey, 'request-taxonomy'], queryFn: vendorVerification.taxonomy, retry: false })
  const vendors = useQuery({
    queryKey: [...vendorQueryKey, 'request-vendors', vendorSearch],
    queryFn: () => vendorAdmin.list({ q: vendorSearch, page_size: 25 }), retry: false,
  })
  const selectedVendor = useQuery({
    queryKey: [...vendorQueryKey, 'profile', supplier], queryFn: () => vendorAdmin.profile(supplier ?? ''), enabled: !!supplier, retry: false,
  })

  function change(key: string, value: string) {
    // Consecutive control events can arrive before the router rerenders.
    const next = new URLSearchParams(window.location.search)
    if (key !== 'page') next.delete('page')
    if (key === 'category' && (next.get('category') ?? '') !== value) next.delete('subcategory')
    if (!value || (key === 'status' && value === 'all')) next.delete(key)
    else next.set(key, value)
    setParams(next,{replace:true})
  }

  const selectedName = selectedVendor.data?.account.business_name || selectedVendor.data?.account.store_name
  const categories = taxonomy.data ?? []

  return <>
    <VendorHeading title="Category Requests">
      <div className="admin-vendor-actions">
        <Link className="admin-button" to="/admin/vendors/categories/legacy">Onboarding and legacy categories</Link>
        <VendorRefresh refresh={() => void requests.refetch()} fetching={requests.isFetching || !datesValid} />
      </div>
    </VendorHeading>
    <section className="admin-panel" aria-label="Category request filters">
      <div className="admin-form">
        <label className="admin-field">Search requests<input type="search" value={filters.search} maxLength={120}
          onChange={event => change('q', event.target.value)} placeholder="Reference, business, category or reason" /></label>
        <label className="admin-field">Find a vendor<input type="search" value={vendorSearch} maxLength={120}
          onChange={event => setVendorSearch(event.target.value)} placeholder="Business name or storefront" /></label>
        <label className="admin-field">Vendor<select value={supplier ?? ''} onChange={event => change('vendor', event.target.value)}>
          <option value="">All vendors</option>
          {supplier && !vendors.data?.rows.some(row => row.id === supplier) && <option value={supplier}>{selectedName || supplier}</option>}
          {vendors.data?.rows.map(row => <option key={row.id} value={row.id}>{row.business_name || row.store_name}</option>)}
        </select></label>
        <label className="admin-field">Category<select value={parent} onChange={event => change('category', event.target.value)}>
          <option value="">All categories</option>
          {categories.filter(item => item.parent_id === null).map(item => <option key={item.id} value={item.id}>{item.name}</option>)}
        </select></label>
        <label className="admin-field">Subcategory<select value={child} onChange={event => change('subcategory', event.target.value)}>
          <option value="">All subcategories</option>
          {categories.filter(item => item.parent_id !== null && (!parent || item.parent_id === parent))
            .map(item => <option key={item.id} value={item.id}>{item.name}</option>)}
        </select></label>
        <label className="admin-field">Submitted from<input type="date" value={filters.from_date ?? ''} onChange={event => change('from', event.target.value)} /></label>
        <label className="admin-field">Submitted through<input type="date" value={filters.to_date ?? ''} onChange={event => change('to', event.target.value)} /></label>
      </div>
      {!datesValid && <p className="admin-error" role="alert">Choose a submission end date on or after the start date.</p>}
      {taxonomy.isError && <p className="admin-error" role="alert">{taxonomy.error.message}</p>}
      {vendors.isError && <p className="admin-error" role="alert">{vendors.error.message}</p>}
    </section>
    <nav className="admin-form-tabs" aria-label="Request status">
      {(Object.keys(categoryTabs) as CategoryTab[]).map(key => <button key={key} type="button" aria-pressed={tab === key}
        className={tab === key ? 'active' : undefined} onClick={() => change('status', key)}>
        {categoryTabs[key]}{requests.data ? ` (${requests.data.counts[key]})` : ''}
      </button>)}
    </nav>
    {requests.isLoading && <VendorLoading />}
    {requests.isError && <p className="admin-error" role="alert">{requests.error.message}</p>}
    {requests.data && <section className="admin-panel" aria-label="Category request results">
      {requests.data.rows.length ? <VendorTable columns={['Request', 'Vendor', 'Requested category', 'Reason', 'Evidence readiness', 'Status', 'Dates', 'Review']}>
        {requests.data.rows.map(row => <tr key={row.id}>
          <td>{row.reference}</td>
          <td><Link to={`/admin/vendors/${row.vendor_id}`}>{row.business_name || row.store_name}</Link>
            <div>Approved categories: {row.approved_categories.join(', ') || '—'}</div></td>
          <td>{row.category_name}{row.parent_name && <div>{row.parent_name}</div>}</td>
          <td className="admin-vendor-breakable">{row.reason || '—'}</td>
          <td>{row.ready ? 'Ready' : 'Outstanding checks'}</td>
          <td><VendorStatusBadge status={row.state} /></td>
          <td><div>Submitted {vendorDate(row.submitted_at)}</div><div>Updated {vendorDate(row.updated_at)}</div></td>
          <td className="admin-vendor-breakable">{row.reviewed_by || '—'}{row.decided_at && <div>{vendorDate(row.decided_at)}</div>}
            <Link to={row.id} aria-label={`View request ${row.reference}`}>View request</Link></td>
        </tr>)}
      </VendorTable> : <VendorEmpty>No category requests match the selected filters.</VendorEmpty>}
      <VendorPager page={page} total={requests.data.count} change={value => change('page', String(value))} />
    </section>}
  </>
}

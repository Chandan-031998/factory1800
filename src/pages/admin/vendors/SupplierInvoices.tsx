import { useRef, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Link, useNavigate, useSearchParams } from 'react-router-dom'
import { invoiceBase, invoiceQueryKey, supplierInvoices } from '../../../services/supplierInvoices'
import { vendorAdmin, vendorQueryKey } from '../../../services/vendorAdmin'
import { vendorDate, vendorPage } from './format'
import { invoiceMoney, invoiceOperationId } from './invoiceAmounts'
import { VendorEmpty, VendorHeading, VendorLoading, VendorPager, VendorRefresh, VendorStatusBadge, VendorTable } from './shared'

export function VendorPicker({ value, onChange, approved = false }: { value: string; onChange: (value: string) => void; approved?: boolean }) {
  const [search, setSearch] = useState('')
  const vendors = useQuery({
    queryKey: [...vendorQueryKey, 'invoice-suppliers', search, approved],
    queryFn: () => vendorAdmin.list({ q: search, wanted_status: approved ? 'approved' : null, page_size: 25 }), retry: false,
  })
  const rows = vendors.data?.rows ?? []
  const selected = useQuery({
    queryKey: [...vendorQueryKey, 'profile', value], queryFn: () => vendorAdmin.profile(value),
    enabled: !!value && vendors.isSuccess && !rows.some(row => row.id === value), retry: false,
  })
  const account = selected.data?.account
  return <>
    <label className="admin-field">Find vendor<input value={search} type="search" maxLength={120}
      onChange={event => setSearch(event.target.value)} placeholder="Business or store name" /></label>
    <label className="admin-field">{approved ? 'Approved vendor' : 'Vendor'}<select value={value} required={approved}
      onChange={event => onChange(event.target.value)}>
      <option value="">{approved ? 'Choose vendor' : 'All vendors'}</option>
      {value && !rows.some(row => row.id === value) && <option value={value}>{account?.business_name || account?.store_name || value}</option>}
      {rows.map(row => <option key={row.id} value={row.id}>{row.business_name || row.store_name}</option>)}
    </select></label>
    {vendors.isError && <p role="alert" className="admin-error">{vendors.error.message}</p>}
  </>
}

function RecordInvoice() {
  const [params] = useSearchParams()
  const [vendor, setVendor] = useState(params.get('vendor') ?? '')
  const attempt = useRef<{ vendor: string; key: string } | null>(null)
  const navigate = useNavigate()
  const client = useQueryClient()
  const create = useMutation({
    mutationFn: async () => {
      if (attempt.current?.vendor !== vendor) attempt.current = { vendor, key: invoiceOperationId() }
      return supplierInvoices.command(null, vendor, 'create', 0, attempt.current.key)
    },
    onSuccess: async invoice => {
      await client.invalidateQueries({ queryKey: invoiceQueryKey })
      navigate(`${invoiceBase}/${invoice.id}`, { replace: true })
    },
  })
  return <>
    <VendorHeading title="Record Supplier Invoice"><Link className="admin-button" to={invoiceBase}>Vendor Invoices</Link></VendorHeading>
    <section className="admin-panel admin-vendor-panel">
      <form className="admin-form" onSubmit={event => { event.preventDefault(); if (vendor) create.mutate() }}>
        <VendorPicker value={vendor} onChange={setVendor} approved />
        {create.isError && <p className="admin-error" role="alert">{create.error.message}</p>}
        <div className="admin-vendor-actions">
          <button className="admin-button primary" type="submit" disabled={!vendor || create.isPending}>Create received invoice draft</button>
        </div>
      </form>
    </section>
  </>
}

function InvoiceList() {
  const [params, setParams] = useSearchParams()
  const page = vendorPage(params.get('page'))
  const vendor = params.get('vendor') ?? ''
  const filters = {
    supplier: vendor || null, status_filter: params.get('status') || null, search: params.get('q') || '',
    from_date: params.get('from'), to_date: params.get('to'), page_number: page,
  }
  const datesValid = !filters.from_date || !filters.to_date || filters.from_date <= filters.to_date
  const query = useQuery({ queryKey: [...invoiceQueryKey, 'list', filters], queryFn: () => supplierInvoices.list(filters), retry: false, enabled: datesValid })
  const summary = query.data?.summary
  function update(key: string, value: string) {
    setParams(previous => {
      const next = new URLSearchParams(previous)
      if (key !== 'page') next.delete('page')
      if (value) next.set(key, value)
      else next.delete(key)
      return next
    }, { replace: true })
  }

  return <>
    <VendorHeading title="Vendor Invoices">
      <div className="admin-vendor-actions">
        <Link className="admin-button primary" to={`${invoiceBase}/new${vendor ? `?vendor=${vendor}` : ''}`}>Record Invoice</Link>
        <Link className="admin-button" to={`${invoiceBase}/legacy${vendor ? `?vendor=${vendor}` : ''}`}>Legacy invoice archive</Link>
        <VendorRefresh refresh={() => void query.refetch()} fetching={query.isFetching || !datesValid} />
      </div>
    </VendorHeading>
    <section className="admin-panel admin-vendor-panel" aria-label="Invoice filters">
      <div className="admin-form">
        <label className="admin-field">Search invoices<input type="search" maxLength={120} value={filters.search}
          onChange={event => update('q', event.target.value)} placeholder="Invoice number, business or fulfilment" /></label>
        <label className="admin-field">Verification status<select value={filters.status_filter ?? ''} onChange={event => update('status', event.target.value)}>
          <option value="">All statuses</option><option value="awaiting">Awaiting verification</option><option value="draft">Draft</option>
          <option value="submitted">Submitted or received</option><option value="resubmitted">Resubmitted</option>
          <option value="under_review">Under review</option><option value="corrections_requested">Corrections requested</option>
          <option value="approved">Approved</option><option value="rejected">Rejected</option>
        </select></label>
        <VendorPicker value={vendor} onChange={value => update('vendor', value)} />
        <label className="admin-field">Invoice date from<input type="date" value={filters.from_date ?? ''} onChange={event => update('from', event.target.value)} /></label>
        <label className="admin-field">Invoice date through<input type="date" value={filters.to_date ?? ''} onChange={event => update('to', event.target.value)} /></label>
      </div>
      {!datesValid && <p className="admin-error" role="alert">Choose an end date on or after the start date.</p>}
    </section>
    {summary && <section className="admin-panel admin-vendor-panel" aria-label="Recorded invoice totals">
      <dl className="supplier-invoice-totals">
        <div><dt>Total recorded invoice value</dt><dd>{invoiceMoney(summary.recorded_paise)}</dd></div>
        <div><dt>Awaiting verification</dt><dd>{summary.awaiting}</dd></div>
        <div><dt>Approved invoice value</dt><dd>{invoiceMoney(summary.approved_paise)}</dd></div>
        <div><dt>Corrections requested</dt><dd>{summary.corrections_requested}</dd></div>
        <div><dt>Rejected invoices</dt><dd>{summary.rejected}</dd></div>
      </dl>
    </section>}
    {query.isLoading && <VendorLoading />}
    {query.isError && <p className="admin-error" role="alert">{query.error.message}</p>}
    {query.data && <section className="admin-panel" aria-label="Supplier invoices">
      {query.data.rows.length ? <VendorTable columns={['Reference', 'Vendor', 'Invoice number', 'Invoice date', 'Received', 'Claimed total', 'Verification', 'Actions']}>
        {query.data.rows.map(row => <tr key={row.id}>
          <td>{row.reference}<div>{row.origin === 'admin' ? 'Received record' : 'Vendor submission'}</div></td>
          <td><Link to={`/admin/vendors/${row.vendor_id}`}>{row.vendor_name}</Link></td>
          <td>{row.supplier_number || '—'}</td><td>{vendorDate(row.invoice_date)}</td><td>{vendorDate(row.received_date)}</td>
          <td>{invoiceMoney(row.total_paise)}</td><td><VendorStatusBadge status={row.state} /></td>
          <td><Link className="admin-button" to={`${invoiceBase}/${row.id}`}>View Invoice</Link></td>
        </tr>)}
      </VendorTable> : <VendorEmpty>No structured invoices match this view.</VendorEmpty>}
      <VendorPager page={page} total={query.data.count} change={value => update('page', String(value))} />
    </section>}
  </>
}

export default function SupplierInvoices({ create = false }: { create?: boolean }) {
  return create ? <RecordInvoice /> : <InvoiceList />
}

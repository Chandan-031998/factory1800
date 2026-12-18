import { useRef, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Link, useNavigate, useSearchParams } from 'react-router-dom'
import { settlements, settlementKey, settlementsBase } from '../../../services/catalogSettlements'
import { VendorPicker } from './SupplierInvoices'
import { vendorDate, vendorPage } from './format'
import { invoiceMoney, invoiceOperationId, parseInvoiceAmount } from './invoiceAmounts'
import { VendorDialog, VendorEmpty, VendorHeading, VendorLoading, VendorPager, VendorRefresh, VendorStatusBadge, VendorTable } from './shared'

function CreateSettlement() {
  const [params] = useSearchParams()
  const [supplier, setSupplier] = useState(params.get('vendor') ?? '')
  const [from, setFrom] = useState('')
  const [through, setThrough] = useState('')
  const [page, setPage] = useState(1)
  const [selected, setSelected] = useState<string[]>([])
  const [confirmed, setConfirmed] = useState(false)
  const [amount, setAmount] = useState('0')
  const [reason, setReason] = useState('')
  const [type, setType] = useState('return_adjustment')
  const retry = useRef<{ input: string; key: string } | null>(null)
  const client = useQueryClient()
  const navigate = useNavigate()
  const range = { supplier, from_day: from, through_day: through }
  const ready = Boolean(supplier && from && through && from <= through)
  const candidates = useQuery({ queryKey: [...settlementKey, 'candidates', range, page], enabled: ready, retry: false,
    queryFn: () => settlements.preview({ ...range, page_number: page }) })
  const preview = useMutation({ mutationFn: () => settlements.preview({ ...range, selected }) })
  const deduction = parseInvoiceAmount(amount)
  const gross = BigInt(preview.data?.gross_paise ?? 0)
  const net = deduction === null ? gross : gross - BigInt(deduction)
  const validDeduction = deduction !== null && deduction >= 0 && deduction <= 2147483647 && net >= 0 && (deduction === 0 || reason.trim().length >= 5)
  const create = useMutation({
    async mutationFn() {
      if (!validDeduction || !preview.data || preview.data.count !== selected.length) throw new Error('Refresh the preview and check the deduction.')
      const body = { from_day: from, through_day: through, orders: selected, preview_token: preview.data.preview_token,
        adjustment_paise: -(deduction ?? 0), adjustment_type: type, reason: reason.trim() }
      const input = JSON.stringify([supplier, body])
      if (retry.current?.input !== input) retry.current = { input, key: invoiceOperationId() }
      return settlements.command(null, supplier, 'create', 0, retry.current.key, body)
    },
    onSuccess: async result => {
      await client.invalidateQueries({ queryKey: settlementKey })
      navigate(`${settlementsBase}/${result.id}`, { replace: true })
    },
  })
  function clear() {
    setSelected([])
    setPage(1)
    preview.reset()
  }

  return <>
    <VendorHeading title="Create Settlement"><Link className="admin-button" to={settlementsBase}>Payments &amp; Settlements</Link></VendorHeading>
    <section className="admin-panel admin-vendor-panel">
      <div className="admin-form">
        <VendorPicker value={supplier} onChange={value => { setSupplier(value); clear() }} />
        <label className="admin-field">Period start<input type="date" value={from} onChange={event => { setFrom(event.target.value); clear() }} /></label>
        <label className="admin-field">Period end<input type="date" value={through} onChange={event => { setThrough(event.target.value); clear() }} /></label>
      </div>
      <p>Eligible fulfilments must be delivered, paid by the customer, clear of applicable returns and past the configured return window.</p>
      {candidates.isLoading && <VendorLoading />}
      {candidates.isError && <p className="admin-error" role="alert">{candidates.error.message}</p>}
      {candidates.data && <>
        {candidates.data.rows.length ? <VendorTable columns={['Select','Fulfilment','Customer order','Delivered','Supplier amount','Approved invoices']}>
          {candidates.data.rows.map(row => <tr key={row.order_id}>
            <td><input type="checkbox" aria-label={`Select ${row.order_reference}`} checked={selected.includes(row.order_id)}
              disabled={!selected.includes(row.order_id) && selected.length >= 100} onChange={event => {
                setSelected(event.target.checked ? [...selected, row.order_id] : selected.filter(id => id !== row.order_id))
                preview.reset()
              }}/></td>
            <td>{row.order_reference}</td><td>{row.customer_order_reference}</td><td>{vendorDate(row.delivered_at)}</td>
            <td>{invoiceMoney(row.gross_paise)}</td><td>{row.invoices.map(invoice => invoice.supplier_number).join(', ') || '—'}</td>
          </tr>)}
        </VendorTable> : <VendorEmpty>No eligible unpaid fulfilments match this period.</VendorEmpty>}
        <VendorPager page={page} total={candidates.data.count} change={setPage}/>
      </>}
      <div className="admin-vendor-actions"><button type="button" className="admin-button primary" disabled={!selected.length || preview.isPending || !ready}
        onClick={() => preview.mutate()}>Preview Settlement ({selected.length})</button></div>
      {preview.isError && <p className="admin-error" role="alert">{preview.error.message}</p>}
    </section>
    {preview.data && <section className="admin-panel admin-vendor-panel">
      <header><h2>Settlement preview</h2></header>
      <p>{preview.data.count} eligible fulfilments selected</p>
      <VendorTable columns={['Fulfilment','Product and quantity','Agreed amount']}>
        {preview.data.rows.map(row => <tr key={row.order_id}><td>{row.order_reference}</td>
          <td>{row.items.map(item => <div key={item.item_id}>{item.name} × {item.quantity}</div>)}</td><td>{invoiceMoney(row.gross_paise)}</td></tr>)}
      </VendorTable>
      <div className="admin-form">
        <label className="admin-field">Authorized deduction (INR)<input value={amount} inputMode="decimal" onChange={event => setAmount(event.target.value)} /></label>
        <label className="admin-field">Deduction type<select value={type} onChange={event => setType(event.target.value)}>
          <option value="return_adjustment">Return adjustment</option><option value="refund_adjustment">Refund adjustment</option><option value="tax">Tax</option>
        </select></label>
        <label className="admin-field full">Authorization or liability reference<textarea value={reason} maxLength={2000} onChange={event => setReason(event.target.value)}/></label>
      </div>
      <dl className="supplier-invoice-totals"><div><dt>Gross eligible earnings</dt><dd>{invoiceMoney(gross)}</dd></div>
        <div><dt>Authorized deduction</dt><dd>{invoiceMoney(deduction)}</dd></div><div><dt>Net payable</dt><dd>{validDeduction ? invoiceMoney(net) : '—'}</dd></div></dl>
      <button type="button" className="admin-button primary" disabled={!validDeduction || preview.data.count !== selected.length}
        onClick={() => setConfirmed(true)}>Confirm settlement creation</button>
    </section>}
    {confirmed && <VendorDialog title="Create this settlement" busy={create.isPending} close={() => setConfirmed(false)}>
      <p>Include {selected.length} fulfilments in one statement with net payable {invoiceMoney(net)}.</p>
      {create.isError && <p className="admin-error" role="alert">{create.error.message}</p>}
      <button type="button" className="admin-button primary" disabled={create.isPending} onClick={() => create.mutate()}>Create Settlement</button>
    </VendorDialog>}
  </>
}

const metrics = {
  eligible_paise: 'Eligible unposted earnings', awaiting_paise: 'Awaiting settlement payment', processing_paise: 'In processing',
  confirmed_paise: 'Confirmed payments', outstanding_paise: 'Outstanding payable', disputed_paise: 'Disputed amount', deductions_paise: 'Authorized deductions',
} as const

function SettlementList() {
  const [params, setParams] = useSearchParams()
  const supplier = params.get('vendor') ?? ''
  const page = vendorPage(params.get('page'))
  const filters = { supplier: supplier || null, from_day: params.get('from'), through_day: params.get('to'), state: params.get('status'),
    order_search: params.get('order') ?? '', settlement_search: params.get('reference') ?? '', page_number: page }
  const query = useQuery({ queryKey: [...settlementKey,'list',filters], queryFn: () => settlements.list(filters), retry: false })
  function filter(key: string, value: string) {
    setParams(old => {
      const next = new URLSearchParams(old)
      if (key !== 'page') next.delete('page')
      if (value) next.set(key,value)
      else next.delete(key)
      return next
    }, { replace: true })
  }
  const summary = query.data?.summary
  return <>
    <VendorHeading title="Payments & Settlements"><div className="admin-vendor-actions">
      <Link className="admin-button primary" to={`${settlementsBase}/new${supplier ? `?vendor=${supplier}` : ''}`}>Create Settlement</Link>
      <Link className="admin-button" to={`${settlementsBase}/legacy`}>Legacy settlement view</Link>
      <VendorRefresh refresh={() => void query.refetch()} fetching={query.isFetching}/>
    </div></VendorHeading>
    <section className="admin-panel admin-vendor-panel" aria-label="Settlement filters"><div className="admin-form">
      <VendorPicker value={supplier} onChange={value => filter('vendor',value)}/>
      <label className="admin-field">From date<input type="date" value={filters.from_day ?? ''} onChange={event => filter('from',event.target.value)}/></label>
      <label className="admin-field">Through date<input type="date" value={filters.through_day ?? ''} onChange={event => filter('to',event.target.value)}/></label>
      <label className="admin-field">Status<select value={filters.state ?? ''} onChange={event => filter('status',event.target.value)}>
        <option value="">All statuses</option>{['pending','processing','completed','failed','disputed'].map(status => <option key={status}>{status}</option>)}
      </select></label>
      <label className="admin-field">Order reference<input type="search" maxLength={120} value={filters.order_search} onChange={event => filter('order',event.target.value)}/></label>
      <label className="admin-field">Settlement or payment reference<input type="search" maxLength={180} value={filters.settlement_search} onChange={event => filter('reference',event.target.value)}/></label>
    </div></section>
    {summary && <section className="admin-panel admin-vendor-panel"><dl className="supplier-invoice-totals">
      {(Object.keys(metrics) as (keyof typeof metrics)[]).map(key => <div key={key}><dt>{metrics[key]}</dt><dd>{invoiceMoney(summary[key])}</dd></div>)}
    </dl>{!!summary.historical_confirmations && <p>{summary.historical_confirmations} historical completed settlements have no exact payment amount recorded.</p>}</section>}
    {query.isLoading && <VendorLoading/>}
    {query.isError && <p className="admin-error" role="alert">{query.error.message}</p>}
    {query.data && <section className="admin-panel">
      {query.data.rows.length ? <VendorTable columns={['Reference','Vendor','Period','Net payable','Confirmed payment','Status','Actions']}>
        {query.data.rows.map(row => <tr key={row.id}><td>{row.id}</td><td>{row.vendor_name}</td>
          <td>{vendorDate(row.cycle_start)} – {vendorDate(row.cycle_end)}</td><td>{invoiceMoney(row.payable_paise)}</td>
          <td>{invoiceMoney(row.confirmed_paise)}</td><td><VendorStatusBadge status={row.status}/></td>
          <td><Link className="admin-button" to={`${settlementsBase}/${row.id}`}>View Settlement</Link></td></tr>)}
      </VendorTable> : <VendorEmpty>No catalogue settlements match the filters.</VendorEmpty>}
      <VendorPager page={page} total={query.data.count} change={value => filter('page',String(value))}/>
    </section>}
  </>
}

export default function VendorSettlements({ create = false }: { create?: boolean }) {
  return create ? <CreateSettlement/> : <SettlementList/>
}

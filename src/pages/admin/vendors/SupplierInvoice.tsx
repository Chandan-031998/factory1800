import { useRef, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Link, useParams } from 'react-router-dom'
import { invoiceBase, invoiceQueryKey, supplierInvoices, type InvoiceAction, type InvoiceDetail, type InvoiceVersion } from '../../../services/supplierInvoices'
import { vendorDate } from './format'
import { invoiceMoney, invoiceOperationId } from './invoiceAmounts'
import { VendorDialog, VendorEmpty, VendorHeading, VendorLoading, VendorRefresh, VendorStatusBadge, VendorTable } from './shared'
import SupplierInvoiceEditor from './SupplierInvoiceEditor'

type Decision = 'start' | 'corrections' | 'approve' | 'reject' | 'flag'
const labels: Record<Decision, string> = {
  start: 'Review Invoice', corrections: 'Request Corrections', approve: 'Approve Invoice', reject: 'Reject Invoice', flag: 'Flag post-approval issue',
}
function isDecision(action: InvoiceAction): action is Decision {
  return Object.hasOwn(labels, action)
}

function agreedTotal(version: InvoiceVersion) {
  return version.lines.reduce((amount, line) => amount + BigInt(line.agreed_unit_paise) * BigInt(line.quantity), 0n)
}

function hasDiscrepancy(version: InvoiceVersion) {
  return BigInt(version.total_paise ?? 0) !== agreedTotal(version)
    || version.lines.some(line => line.agreed_unit_paise !== line.reported_unit_paise)
}

function InvoiceDecision({ invoice, operation, required, close }: {
  invoice: InvoiceDetail; operation: Decision; required: boolean; close: () => void
}) {
  const client = useQueryClient()
  const [snapshot] = useState(invoice)
  const [reason, setReason] = useState('')
  const attempt = useRef<{ reason: string; key: string } | null>(null)
  const command = useMutation({
    async mutationFn() {
      const note = reason.trim()
      if (attempt.current?.reason !== note) attempt.current = { reason: note, key: invoiceOperationId() }
      return supplierInvoices.command(snapshot.id, snapshot.vendor_id, operation, snapshot.revision, attempt.current.key, { reason: note })
    },
    onSuccess: async () => {
      await client.invalidateQueries({ queryKey: invoiceQueryKey })
      close()
    },
  })
  return <VendorDialog title={labels[operation]} busy={command.isPending} close={close}>
    <form onSubmit={event => { event.preventDefault(); if (!required || reason.trim()) command.mutate() }}>
      <label className="admin-field">{operation === 'approve' && required ? 'Discrepancy explanation (required)' : `Reason (${required ? 'required' : 'optional'})`}
        <textarea maxLength={2000} required={required} value={reason} onChange={event => setReason(event.target.value)} disabled={command.isPending} />
      </label>
      {command.isError && <p className="admin-error" role="alert">{command.error.message}</p>}
      <div className="admin-vendor-actions"><button className="admin-button" type="button" onClick={close} disabled={command.isPending}>Cancel</button>
        <button className="admin-button primary" type="submit" disabled={command.isPending || (required && !reason.trim())}>{labels[operation]}</button></div>
    </form>
  </VendorDialog>
}

function OriginalPreview({ invoice, version, close }: { invoice: string; version: InvoiceVersion; close: () => void }) {
  const preview = useQuery({
    queryKey: [...invoiceQueryKey, 'preview', invoice, version.number],
    queryFn: () => supplierInvoices.original(invoice, version.number),
    retry: false, gcTime: 0, staleTime: 0, refetchOnWindowFocus: false,
  })
  return <VendorDialog title={version.document?.filename || 'Original supplier invoice'} wide close={close}>
    <div className="admin-vendor-actions">
      <VendorRefresh refresh={() => void preview.refetch()} fetching={preview.isFetching} />
      <button type="button" className="admin-button" onClick={close}>Close</button>
    </div>
    {preview.isLoading && <VendorLoading />}
    {preview.isError && <p className="admin-error" role="alert">{preview.error.message}</p>}
    {preview.data && <iframe title="Original supplier PDF" sandbox="" referrerPolicy="no-referrer" src={preview.data} />}
  </VendorDialog>
}

function InvoiceSummary({ version, invoice, print = false }: { version: InvoiceVersion; invoice: InvoiceDetail; print?: boolean }) {
  const discrepancy = hasDiscrepancy(version)
  const agreed = agreedTotal(version)
  const earnings = version.lines.reduce((amount, line) => amount + BigInt(line.eligible_earning_paise), 0n)
  const matchedLines = version.lines.reduce((amount, line) => amount + BigInt(line.matched_paise), 0n)
  const claim = BigInt(version.total_paise ?? 0)
  const matched = matchedLines < claim ? matchedLines : claim
  return <article className="admin-commercial-document">
    {print && <><h1>Received supplier invoice summary</h1><p>{invoice.reference} · {invoice.vendor_name} · Version {version.number}</p></>}
    <dl className="admin-kv admin-vendor-breakable">
      <dt>Supplier invoice</dt><dd>{version.supplier_number || '—'}</dd>
      <dt>Supplier business</dt><dd>{version.supplier_business || '—'}</dd>
      <dt>Tax registration</dt><dd>{version.supplier_tax_id || '—'}</dd>
      <dt>Invoice date</dt><dd>{vendorDate(version.invoice_date)}</dd>
      <dt>Received date</dt><dd>{vendorDate(version.received_date)}</dd>
      <dt>Original PDF</dt><dd>{version.document ? `${version.document.filename} · ${version.document.size_bytes.toLocaleString('en-IN')} bytes` : '—'}</dd>
      <dt>Supplier subtotal</dt><dd>{invoiceMoney(version.subtotal_paise)}</dd>
      <dt>Supplier-reported tax</dt><dd>{invoiceMoney(version.tax_paise)} · {version.tax_mode}</dd>
      <dt>Adjustment</dt><dd>{invoiceMoney(version.adjustment_paise)} {version.adjustment_reason && `· ${version.adjustment_reason}`}</dd>
      <dt>Shared notes</dt><dd className="admin-commercial-text">{version.shared_notes || '—'}</dd>
      {!print && version.internal_note && <><dt>Internal Admin notes</dt><dd className="admin-commercial-text">{version.internal_note}</dd></>}
    </dl>
    <dl className="supplier-invoice-totals">
      <div><dt>Invoice amount</dt><dd>{invoiceMoney(version.total_paise)}</dd></div>
      <div><dt>Agreed supply value</dt><dd>{invoiceMoney(agreed)}</dd></div>
      <div><dt>Eligible posted earnings</dt><dd>{invoiceMoney(earnings)}</dd></div>
      <div><dt>Matched to earnings</dt><dd>{invoiceMoney(matched)}</dd></div>
      <div><dt>Unmatched invoice amount</dt><dd>{version.total_paise === null ? '—' : invoiceMoney(claim - matched)}</dd></div>
    </dl>
    {discrepancy && <p className="admin-notice">The submitted invoice differs from the agreed supply amounts. Review the reported prices, tax and adjustments.</p>}
    {version.lines.some(line => !line.currently_eligible) && <p className="admin-notice">Eligibility changed for at least one fulfilment item.</p>}
    <h3>Fulfilment lines</h3>
    {version.lines.length ? <VendorTable columns={['Fulfilment', 'Item', 'Quantity', 'Agreed unit', 'Reported unit', 'Reported total', 'Earning or settlement']}>
      {version.lines.map(line => <tr key={line.item_id}>
        <td>{print ? line.order_number : <Link to={`/admin/vendors/orders/${line.order_id}`}>{line.order_number}</Link>}</td>
        <td>{line.product_name}{line.variant_description && <div>{line.variant_description}</div>}</td><td>{line.quantity}</td>
        <td>{invoiceMoney(line.agreed_unit_paise)}</td><td>{invoiceMoney(line.reported_unit_paise)}</td><td>{invoiceMoney(line.reported_paise)}</td>
        <td className="admin-vendor-breakable">{line.earning_id
          ? <><div>Earning {line.earning_id}</div>{line.settlement_status && <div>Settlement <VendorStatusBadge status={line.settlement_status} /><div>{line.settlement_id}</div></div>}</>
          : 'No matching earning posted'}</td>
      </tr>)}
    </VendorTable> : <VendorEmpty>No fulfilment items recorded.</VendorEmpty>}
  </article>
}

export default function SupplierInvoice({ print = false }: { print?: boolean }) {
  const { id = '', version: versionParam = '' } = useParams()
  const [selected, setSelected] = useState<number | null>(null)
  const [operation, setOperation] = useState<Decision | null>(null)
  const [preview, setPreview] = useState<InvoiceVersion | null>(null)
  const valid = /^[a-f\d]{8}-(?:[a-f\d]{4}-){3}[a-f\d]{12}$/i.test(id)
  const query = useQuery({
    queryKey: [...invoiceQueryKey, 'detail', id], queryFn: () => supplierInvoices.detail(id), enabled: valid, retry: false,
  })
  const download = useMutation({
    async mutationFn(version: number) {
      const url = await supplierInvoices.original(id, version, true)
      const link = document.createElement('a')
      link.href = url
      link.referrerPolicy = 'no-referrer'
      link.click()
    },
  })
  const invoice = query.data
  if (!valid) return <VendorEmpty>Invoice ID is invalid.</VendorEmpty>
  if (query.isLoading) return <VendorLoading />
  if (query.isError) return <><VendorHeading title="Received supplier invoice"><Link to={invoiceBase}>Vendor Invoices</Link></VendorHeading>
    <p className="admin-error" role="alert">{query.error.message}</p></>
  if (!invoice) return null
  const current = invoice.versions.find(version => version.number === invoice.version)
  const displayed = invoice.versions.find(version => version.number === (print ? Number(versionParam) : selected)) ?? (!print ? current : undefined)
  const edit = invoice.allowed_actions.includes('save')
  const history = invoice.versions.filter(version => !!version.submitted_at)

  if (print) return <section className="admin-commercial-print">
    <div className="admin-vendor-actions"><Link className="admin-button" to={`${invoiceBase}/${id}`}>Back to invoice</Link>
      {displayed?.submitted_at && <button className="admin-button primary" onClick={() => window.print()}>Print received invoice summary</button>}</div>
    {displayed?.submitted_at ? <InvoiceSummary invoice={invoice} version={displayed} print /> : <VendorEmpty>Submitted invoice version unavailable.</VendorEmpty>}
  </section>
  return <>
    <VendorHeading title={`Supplier invoice ${invoice.reference}`} detail={invoice.origin === 'admin' ? 'Received supplier invoice record' : 'Vendor-submitted supplier invoice'}>
      <div className="admin-vendor-actions">
        <Link className="admin-button" to={invoiceBase}>Vendor Invoices</Link>
        {history.length > 0 && <a href="#invoice-history" className="admin-button">View Invoice History</a>}
        <VendorRefresh refresh={() => void query.refetch()} fetching={query.isFetching} />
      </div>
    </VendorHeading>
    <section className="admin-panel admin-vendor-panel">
      <header><h2><Link to={`/admin/vendors/${invoice.vendor_id}`}>{invoice.vendor_name}</Link></h2><VendorStatusBadge status={invoice.state} /></header>
      {invoice.approved_version && <p>Approved version {invoice.approved_version}</p>}
      <div className="admin-vendor-actions">{invoice.allowed_actions.filter(isDecision).map(action =>
        <button type="button" key={action} className={`admin-button ${action === 'start' || action === 'approve' ? 'primary' : ''}`}
          disabled={action === 'approve' && (!current?.document?.available || current.lines.some(line => !line.currently_eligible))}
          onClick={() => setOperation(action)}>{labels[action]}</button>)}</div>
    </section>
    {edit && <SupplierInvoiceEditor key={`${id}-${invoice.revision}`} invoice={invoice} seed={invoice.versions[0]} />}
    {displayed && <section className="admin-panel admin-vendor-panel">
      <header><h2>Submitted version {displayed.number}</h2><span>{vendorDate(displayed.submitted_at)}</span></header>
      <div className="admin-vendor-actions">
        {displayed.document?.available && <>
          <button type="button" className="admin-button" onClick={() => setPreview(displayed)}>Preview Original</button>
          <button type="button" className="admin-button" disabled={download.isPending} onClick={() => download.mutate(displayed.number)}>Download Original</button>
        </>}
        {displayed.document && !displayed.document.available && <span>Original PDF unavailable</span>}
        <Link className="admin-button" to={`${invoiceBase}/${id}/print/${displayed.number}`}>Printable received summary</Link>
      </div>
      {download.isError && <p className="admin-error" role="alert">{download.error.message}</p>}
      <InvoiceSummary invoice={invoice} version={displayed} />
    </section>}
    {!!history.length && <section id="invoice-history" className="admin-panel admin-vendor-panel">
      <header><h2>Invoice history</h2></header>
      <div className="admin-vendor-actions">{history.map(version => <button type="button" key={version.number} className="admin-button"
        aria-pressed={displayed?.number === version.number} onClick={() => setSelected(version.number)}>Version {version.number}</button>)}</div>
      <VendorTable columns={['Action', 'Verification', 'Version', 'Date', 'Actor', 'Reason']}>
        {invoice.events.map(event => <tr key={event.id}><td>{isDecision(event.action) ? labels[event.action] : 'Submit invoice'}</td><td><VendorStatusBadge status={event.state} /></td><td>{event.version || '—'}</td>
          <td>{new Date(event.occurred_at).toLocaleString('en-IN', { timeZone: 'Asia/Kolkata' })}</td><td className="admin-vendor-breakable">{event.actor_side}<div>{event.actor_id}</div></td>
          <td className="admin-vendor-breakable">{event.reason || '—'}</td></tr>)}
      </VendorTable>
    </section>}
    {operation && <InvoiceDecision invoice={invoice} operation={operation}
      required={operation === 'corrections' || operation === 'reject' || operation === 'flag' || (operation === 'approve' && !!current && hasDiscrepancy(current))}
      close={() => setOperation(null)} />}
    {preview && <OriginalPreview invoice={id} version={preview} close={() => setPreview(null)} />}
  </>
}

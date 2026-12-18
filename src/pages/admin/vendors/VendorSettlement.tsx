import { useRef, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Link, useParams } from 'react-router-dom'
import { settlements, settlementKey, settlementsBase, type SettlementAction, type SettlementStatement } from '../../../services/catalogSettlements'
import { vendorDate, vendorDateInput } from './format'
import { invoiceAmountInput, invoiceMoney, invoiceOperationId, parseInvoiceAmount } from './invoiceAmounts'
import { settlementCsv } from './settlementFiles'
import { VendorDialog, VendorEmpty, VendorHeading, VendorLoading, VendorRefresh, VendorStatusBadge, VendorTable } from './shared'

const labels: Record<SettlementAction,string> = {
  processing:'Start processing', failed:'Record failed attempt', retry:'Return to pending', question:'Open settlement dispute',
  resolve:'Review Dispute', adjust:'Record authorized adjustment', payment:'Record Payment', reconcile:'Reconcile Supplier Invoice',
}

function saveCSV(statement: SettlementStatement, advice = false) {
  const csv = settlementCsv(statement, advice)
  const url = URL.createObjectURL(new Blob(['\uFEFF',csv], { type: 'text/csv;charset=utf-8' }))
  const link = document.createElement('a')
  link.href = url
  link.download = `${advice ? 'payment-advice' : 'settlement'}-${statement.id}.csv`
  link.click()
  setTimeout(() => URL.revokeObjectURL(url), 1000)
}

function StatementBody({ statement, advice = false }: { statement: SettlementStatement; advice?: boolean }) {
  return <article className="admin-commercial-document">
    <h2>{advice ? 'Payment advice' : 'Settlement statement'}</h2>
    <dl className="admin-kv admin-vendor-breakable">
      <dt>Factory1800</dt><dd>{[statement.company.business_name,statement.company.business_address,statement.company.support_email].filter(Boolean).join(' · ') || 'Factory1800'}</dd>
      <dt>Vendor</dt><dd>{statement.vendor_name}{statement.vendor_contact && ` · ${statement.vendor_contact}`}</dd>
      <dt>Settlement reference</dt><dd>{statement.reference}</dd>
      <dt>Settlement period</dt><dd>{vendorDate(statement.cycle_start)} – {vendorDate(statement.cycle_end)}</dd>
      <dt>Payment date</dt><dd>{vendorDate(statement.payment_date)}</dd>
      <dt>Payment method</dt><dd>{statement.payment_method?.replaceAll('_',' ') || '—'}</dd>
      <dt>Payment reference</dt><dd>{statement.payment_reference || '—'}</dd>
    </dl>
    <dl className="supplier-invoice-totals">
      <div><dt>Gross earnings</dt><dd>{invoiceMoney(statement.gross_paise)}</dd></div>
      <div><dt>Authorized deductions</dt><dd>{invoiceMoney(statement.deductions_paise)}</dd></div>
      <div><dt>Net payable</dt><dd>{invoiceMoney(statement.payable_paise)}</dd></div>
      <div><dt>Confirmed payment</dt><dd>{invoiceMoney(statement.confirmed_paise)}</dd></div>
      <div><dt>Remaining balance</dt><dd>{invoiceMoney(statement.remaining_paise)}</dd></div>
    </dl>
    {!advice && <>
      <h3>Fulfilments and adjustments</h3>
      <VendorTable columns={['Fulfilment','Customer order','Products and quantities','Amount','Reason']}>
        {statement.lines.map(line => <tr key={line.id}><td>{line.order_reference ?? line.type.replaceAll('_',' ')}</td>
          <td>{line.customer_order_reference || '—'}</td><td>{line.items.length ? line.items.map(item => <div key={item.item_id}>
            {item.name}{item.variant && ` · ${item.variant}`} × {item.quantity} @ {invoiceMoney(item.unit_paise)}
          </div>) : line.type === 'earning' ? 'Historical line snapshot unavailable' : '—'}</td>
          <td>{invoiceMoney(line.amount_paise)}</td><td>{line.reason || '—'}</td></tr>)}
      </VendorTable>
    </>}
  </article>
}

function ActionDialog({ statement, operation, close }: { statement: SettlementStatement; operation: SettlementAction; close: () => void }) {
  const client = useQueryClient()
  const [snapshot] = useState(statement)
  const [confirmed, setConfirmed] = useState(false)
  const [amount, setAmount] = useState(invoiceAmountInput(BigInt(snapshot.payable_paise)))
  const [file, setFile] = useState<File | null>(null)
  const uploaded = useRef<{ file: File; path: string } | null>(null)
  const attempt = useRef<{ input: string; key: string } | null>(null)
  const payment = operation === 'payment'
  const noteRequired = ['question','resolve','adjust','failed','reconcile'].includes(operation)
  const change = useMutation({
    async mutationFn(form: FormData) {
      const value = (name: string) => String(form.get(name) ?? '').trim()
      const body: Record<string,string | number | boolean | null> = { reason:value('reason') }
      if (payment) {
        const paid = parseInvoiceAmount(amount)
        if (!confirmed || paid === null || BigInt(paid) !== BigInt(snapshot.payable_paise) || paid <= 0) {
          throw new Error('Confirm the completed external payment for the exact full payable amount.')
        }
        if (file && uploaded.current?.file !== file) {
          if (!file.size || file.size > 10485760 || file.type !== 'application/pdf') throw new Error('Choose a proof PDF within 10 MiB.')
          uploaded.current = { file, path: await settlements.uploadProof(snapshot.id,file,invoiceOperationId()) }
        }
        Object.assign(body,{ amount_paise:paid,payment_date:value('date'),payment_method:value('method'),payment_reference:value('reference'),
          proof_path:file ? uploaded.current?.path ?? null : null,confirmed })
      } else if (operation === 'reconcile') body.invoice_id = value('invoice')
      else if (operation === 'adjust') {
        const paise = parseInvoiceAmount(value('adjustment'))
        if (paise === null || paise === 0 || Math.abs(paise) > 2147483647) throw new Error('Enter a valid signed adjustment in rupees.')
        Object.assign(body,{ adjustment_type:value('type'),adjustment_paise:paise })
      }
      const input = JSON.stringify(body)
      if (attempt.current?.input !== input) attempt.current = { input, key:invoiceOperationId() }
      return settlements.command(snapshot.id,snapshot.vendor_id,operation,snapshot.revision,attempt.current.key,body)
    },
    onSuccess: async () => { await client.invalidateQueries({ queryKey:settlementKey }); close() },
  })
  return <VendorDialog title={labels[operation]} close={close} busy={change.isPending}>
    <form className="admin-form" onSubmit={event => { event.preventDefault(); change.mutate(new FormData(event.currentTarget)) }}>
      {payment && <>
        <p className="full">{snapshot.vendor_name} · {snapshot.reference}</p>
        <label className="admin-field">Actual payment amount (INR)<input value={amount} inputMode="decimal" onChange={event => setAmount(event.target.value)} required/></label>
        <label className="admin-field">Payment date<input name="date" type="date" required max={vendorDateInput(new Date())}/></label>
        <label className="admin-field">Payment method<select name="method"><option value="bank_transfer">Bank transfer</option><option value="upi">UPI</option></select></label>
        <label className="admin-field">Bank reference or UTR<input name="reference" minLength={4} maxLength={180} required/></label>
        <label className="admin-field full">Payment proof PDF (optional)<input accept="application/pdf" type="file"
          onChange={event => setFile(event.target.files?.[0] ?? null)}/></label>
        <label className="admin-check full"><input type="checkbox" required checked={confirmed} onChange={event => setConfirmed(event.target.checked)}/>
          I verified the full payment was completed externally.</label>
      </>}
      {operation === 'reconcile' && <label className="admin-field full">Approved supplier invoice<select name="invoice" required>
        <option value="">Choose approved invoice</option>{snapshot.invoices.map(invoice => <option key={invoice.id} value={invoice.id}>
          {invoice.supplier_number} · {invoice.covered_lines}/{invoice.invoice_lines} lines · {invoiceMoney(invoice.matching_line_paise)} matched
        </option>)}
      </select></label>}
      {operation === 'adjust' && <>
        <label className="admin-field">Adjustment type<select name="type"><option value="return_adjustment">Return</option>
          <option value="refund_adjustment">Refund</option><option value="tax">Tax</option></select></label>
        <label className="admin-field">Signed amount (INR)<input name="adjustment" inputMode="decimal" required/></label>
      </>}
      <label className="admin-field full">{payment ? 'Internal Admin notes' : noteRequired ? 'Reason (required)' : 'Reason (optional)'}
        <textarea name="reason" maxLength={2000} minLength={operation === 'adjust' ? 5 : undefined} required={noteRequired}/>
      </label>
      {change.isError && <p className="admin-error full" role="alert">{change.error.message}</p>}
      <button className="admin-button primary" disabled={change.isPending || (payment && !confirmed)}>{payment ? 'Confirm recorded payment' : labels[operation]}</button>
    </form>
  </VendorDialog>
}

export default function VendorSettlement({ print }: { print?: 'statement' | 'payment-advice' }) {
  const { id = '' } = useParams()
  const [action, setAction] = useState<SettlementAction | null>(null)
  const valid = /^[a-f\d]{8}-(?:[a-f\d]{4}-){3}[a-f\d]{12}$/i.test(id)
  const query = useQuery({ queryKey:[...settlementKey,'statement',id], queryFn:() => settlements.statement(id), retry:false, enabled:valid })
  const proof = useMutation({ async mutationFn() {
    const link = document.createElement('a')
    link.href = await settlements.proof(id)
    link.referrerPolicy = 'no-referrer'
    link.click()
  } })
  if (!valid) return <VendorEmpty>Settlement ID is invalid.</VendorEmpty>
  if (query.isLoading) return <VendorLoading/>
  if (query.isError) return <><Link to={settlementsBase}>Payments &amp; Settlements</Link><p className="admin-error" role="alert">{query.error.message}</p></>
  const statement = query.data
  if (!statement) return null
  const advice = print === 'payment-advice'
  if (advice && !statement.confirmed_paise) return <VendorEmpty>Recorded payment advice is unavailable.</VendorEmpty>
  if (print) return <section className="admin-commercial-print">
    <div className="admin-vendor-actions"><Link className="admin-button" to={`${settlementsBase}/${id}`}>Back to settlement</Link>
      <button type="button" className="admin-button" onClick={() => window.print()}>Print {advice ? 'payment advice' : 'statement'}</button>
      <button type="button" className="admin-button" onClick={() => saveCSV(statement,advice)}>Download {advice ? 'Payment Advice' : 'Statement'}</button>
    </div><StatementBody statement={statement} advice={advice}/>
  </section>

  return <>
    <VendorHeading title="Settlement details" detail={statement.vendor_name}>
      <div className="admin-vendor-actions"><Link className="admin-button" to={settlementsBase}>Payments &amp; Settlements</Link>
        <VendorRefresh refresh={() => void query.refetch()} fetching={query.isFetching}/></div>
    </VendorHeading>
    <section className="admin-panel admin-vendor-panel">
      <header><h2>Verification and payment</h2><VendorStatusBadge status={statement.status}/></header>
      <div className="admin-vendor-actions">
        {statement.allowed_actions.filter(operation => operation !== 'reconcile' || statement.invoices.length).map(operation =>
          <button key={operation} type="button" className={`admin-button${operation === 'payment' ? ' primary' : ''}`} onClick={() => setAction(operation)}>{labels[operation]}</button>)}
        <Link className="admin-button" to={`${settlementsBase}/${id}/statement`}>Printable statement</Link>
        <button type="button" className="admin-button" onClick={() => saveCSV(statement)}>Download Statement</button>
        <a className="admin-button" href="#payment-history">View Payment History</a>
        {statement.confirmed_paise && <Link className="admin-button" to={`${settlementsBase}/${id}/payment-advice`}>Payment Advice</Link>}
        {statement.history.some(event => event.proof_available) && <button type="button" className="admin-button"
          disabled={proof.isPending} onClick={() => proof.mutate()}>Download Payment Proof</button>}
      </div>
      {proof.isError && <p className="admin-error" role="alert">{proof.error.message}</p>}
      <StatementBody statement={statement}/>
    </section>
    <section className="admin-panel admin-vendor-panel"><header><h2>Supplier invoice reconciliation</h2></header>
      {statement.invoices.length ? <VendorTable columns={['Invoice','Approved version','Covered lines','Agreed amount covered','Matched line amount','Claim total']}>
        {statement.invoices.map(invoice => <tr key={invoice.id}><td><Link to={`/admin/vendors/vendor-invoices/${invoice.id}`}>{invoice.supplier_number}</Link></td>
          <td>{invoice.version}</td><td>{invoice.covered_lines} / {invoice.invoice_lines}</td><td>{invoiceMoney(invoice.covered_agreed_paise)}</td>
          <td>{invoiceMoney(invoice.matching_line_paise)}</td><td>{invoiceMoney(invoice.total_paise)}</td></tr>)}
      </VendorTable> : <VendorEmpty>No approved structured invoice covers these fulfilments.</VendorEmpty>}
    </section>
    <section className="admin-panel admin-vendor-panel" id="payment-history"><header><h2>Payment and dispute history</h2></header>
      <VendorTable columns={['Event','Date','Status','Finding']}>{statement.history.map(event => <tr key={event.id}>
        <td>{event.action.replace(/^catalog\.settlement_/,'').replace(/_v6$/,'').replaceAll('_',' ')}</td>
        <td>{vendorDate(event.date)}</td><td>{event.status ? <VendorStatusBadge status={event.status}/> : '—'}</td>
        <td>{event.invoice && <div>{event.invoice.reference} · version {event.invoice.version}</div>}{event.reason || '—'}</td>
      </tr>)}</VendorTable>
    </section>
    {action && <ActionDialog statement={statement} operation={action} close={() => setAction(null)}/>}
  </>
}

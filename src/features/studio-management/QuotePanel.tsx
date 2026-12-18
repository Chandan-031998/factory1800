import { newRequestId } from '../../lib/requestId'
import { useState, type FormEvent } from 'react'
import { useQuery } from '@tanstack/react-query'
import { components, managementKey, studioManagement, type Charge, type Quote, type WorkflowStatus } from './api'
import { AdminSection, ErrorText, Status } from './shared'
import { chargeLabel, dateLabel, money, paise, rupees, todayInIndia } from './format'
import { useTask } from './useTask'
import { commerceKey, studioCommerce } from '../studio-commerce/api'
import type { Json } from '../../types/database.types'

interface EditLine { key: string; component: Charge; description: string; quantity: string; selling: string; internal: string }
const newLine = (): EditLine => ({ key: newRequestId(), component: 'base', description: '', quantity: '1', selling: '', internal: '' })
const terminal = new Set(['accepted','rejected','revision_requested','superseded','withdrawn'])
const canPrepare = new Set(['under_review','quotation_prepared','quotation_sent','quotation_rejected'])

export function QuotePanel({ id, status, quotes, admin, categoryId, refresh }: {
  id: string; status: WorkflowStatus; quotes: Quote[]; admin: boolean; categoryId?:string|null; refresh: () => Promise<unknown>
}) {
  const [selected, select] = useState('')
  const [editing, edit] = useState<Quote | 'new' | null>(null)
  const [decision, setDecision] = useState<'send_quote' | 'discard_quote' | 'accept_quote' | 'reject_quote' | 'revise_quote' | null>(null)
  const [remarks, setRemarks] = useState('')
  const [busyPdf, setBusyPdf] = useState(false)
  const quote = quotes.find((item) => item.id === selected) ?? quotes[0]
  const draft = quotes.find((item) => item.status === 'draft')
  const { busy, error, run } = useTask()
  const settings = useQuery({ queryKey: [...managementKey, 'settings'], queryFn: studioManagement.settings, enabled: admin && editing === 'new' })

  const commerce = useQuery({queryKey:[...commerceKey,'settings'],queryFn:()=>studioCommerce.settings(),enabled:admin&&editing==='new'&&Boolean(categoryId),retry:false})
  const categoryAdvance = commerce.data?.categories?.find(category=>category.id===categoryId)?.advance_bps
  const defaults = settings.data && {...settings.data,default_advance_bps:categoryAdvance??settings.data.default_advance_bps}

  const [confirmFixed,setConfirmFixed]=useState(false)
  const fixed = useQuery({queryKey:[...managementKey,'configured-price',id,status],queryFn:()=>studioManagement.configuredPrice(id),
    enabled:admin&&status==='under_review'&&!draft,retry:false})
  const configured = fixed.data && typeof fixed.data.unit_price_paise==='number' ? fixed.data : null

  async function perform(operation: string, payload: Json) {
    const response = await studioManagement.action(id, operation, payload)
    await refresh()
    if (response.id) select(response.id)
    setDecision(null)
    setRemarks('')
    return response
  }
  function showDecision(value: typeof decision) { setRemarks(''); setDecision(value) }
  return <AdminSection title={quote?.pricing_basis==='configured'?'Price confirmation':'Quotations'} actions={admin && canPrepare.has(status) && !draft && !editing &&
    (configured ? <button className="admin-button primary" type="button" onClick={()=>setConfirmFixed(true)}>Send configured price</button>
      : <button className="admin-button primary" type="button" onClick={() => edit('new')}>Prepare quotation</button>)}>
    <ErrorText error={error ?? settings.error}/>
    {confirmFixed&&configured&&<div className="studio-decision">
      <p>Send {money(configured.unit_price_paise)} before tax for one customized product?</p>
      <div className="studio-management-actions">
        <button className="admin-button primary" type="button" disabled={busy} onClick={()=>void run(async()=>{
          const invoice=await studioManagement.sendConfiguredPrice(id,configured.unit_price_paise)
          setConfirmFixed(false)
          await refresh()
          if(invoice)select(invoice)
        })}>Confirm and send</button>
        <button className="admin-button" type="button" disabled={busy} onClick={()=>setConfirmFixed(false)}>Cancel</button>
      </div>
    </div>}
    {editing && <QuoteEditor key={editing === 'new' ? editing + String(settings.data?.id) + String(categoryAdvance) : editing.id}
      quote={editing === 'new' ? undefined : editing} defaults={defaults}
      onClose={() => edit(null)} busy={busy || settings.isLoading || commerce.isLoading}
      onSave={(payload) => void run(async () => { await perform('save_quote', payload); edit(null) })}/>}
    {!editing && !quote && <p>{admin ? 'No quotations have been prepared for this request.' : 'No quotation has been sent yet.'}</p>}
    {!editing && quote && <>
      <label className="studio-management-select">{quote.pricing_basis==='configured'?'Price confirmation version':'Quotation version'}<select value={quote.id} onChange={(event) => { select(event.target.value); setDecision(null) }}>
        {quotes.map((item) => <option value={item.id} key={item.id}>{item.number} · {item.status.replaceAll('_', ' ')}</option>)}
      </select></label>
      <QuotePreview quote={quote} admin={admin}/>
      <div className="studio-management-actions">
        <button className="admin-button" type="button" disabled={busyPdf || busy} onClick={() => void run(async () => {
          setBusyPdf(true)
          try { await studioManagement.pdf(quote.id, quote.number) } finally { setBusyPdf(false) }
        })}>{busyPdf ? 'Preparing PDF…' : quote.pricing_basis==='configured'?'Download price confirmation PDF':'Download quotation PDF'}</button>
        {admin && quote.status === 'draft' && status === 'quotation_prepared' && <>
          <button type="button" className="admin-button" onClick={() => edit(quote)}>Edit draft</button>
          <button type="button" className="admin-button primary" onClick={() => showDecision('send_quote')}>Send quotation</button>
          <button type="button" className="admin-button" onClick={() => showDecision('discard_quote')}>Withdraw draft</button>
        </>}
        {admin && canPrepare.has(status) && !draft && (terminal.has(quote.status) || quote.status === 'sent') && quote.sent_at &&
          <button type="button" className="admin-button" disabled={busy}
            onClick={() => void run(() => perform('save_quote', { source_id: quote.id }))}>
            {quote.id === quotes[0]?.id && ['sent','revision_requested','rejected'].includes(quote.status) ? 'Create revised quotation' : 'Duplicate as draft'}
          </button>}
        {!admin && quote.status === 'sent' && status === 'quotation_sent' && quote.valid_until >= todayInIndia() && <>
          <button type="button" className="admin-button primary" onClick={() => showDecision('accept_quote')}>{quote.pricing_basis==='configured'?'Accept price':'Accept quotation'}</button>
          <button type="button" className="admin-button" onClick={() => showDecision('reject_quote')}>{quote.pricing_basis==='configured'?'Decline price':'Reject quotation'}</button>
          <button type="button" className="admin-button" onClick={() => showDecision('revise_quote')}>Request revision</button>
        </>}
      </div>
      {quote.status === 'sent' && quote.valid_until < todayInIndia() && <p>This quotation has expired.</p>}
      {decision && <form className="studio-management-form studio-decision" onSubmit={(event) => {
        event.preventDefault()
        void run(() => perform(decision, { id: quote.id, updated_at: quote.updated_at, note: remarks }))
      }}>
        <p>Confirm {decision.replaceAll('_',' ')} for {quote.number}.</p>
        {['revise_quote','reject_quote'].includes(decision) && <label>{decision === 'revise_quote' ? 'Requested changes' : 'Reason (optional)'}
          <textarea value={remarks} maxLength={4000} required={decision === 'revise_quote'} onChange={(event) => setRemarks(event.target.value)}/>
        </label>}
        <div className="studio-management-actions">
          <button className="admin-button primary" type="submit" disabled={busy}>Confirm</button>
          <button className="admin-button" type="button" disabled={busy} onClick={() => setDecision(null)}>Cancel</button>
        </div>
      </form>}
    </>}
  </AdminSection>
}

function QuotePreview({ quote, admin }: { quote: Quote; admin: boolean }) {
  return <article className="studio-quote-preview">
    <header><div><h3>{quote.number}</h3><p>{quote.product_name} · {quote.customer_name}</p></div><Status value={quote.status}/></header>
    <div className="studio-management-terms">
      <span>Issued {dateLabel(quote.quotation_date)}</span><span>Valid through {dateLabel(quote.valid_until)}</span>
      <span>Production {quote.production_days} days</span><span>Estimated delivery {dateLabel(quote.estimated_delivery)}</span>
    </div>
    <div className="admin-table-wrap"><table className="admin-table">
      <thead><tr><th>Line item</th><th>Quantity</th><th>Unit selling price</th>{admin && <th>Unit production cost</th>}<th>Amount</th></tr></thead>
      <tbody>{quote.items.map((line, index) => <tr key={line.id ?? index}>
        <td>{line.description}<small>{chargeLabel(line.component)}</small></td><td>{line.quantity}</td><td>{money(line.unit_price_paise)}</td>
        {admin && <td>{money(line.unit_internal_paise)}</td>}<td>{money(line.line_total_paise)}</td>
      </tr>)}</tbody>
    </table></div>
    <dl className="studio-quote-totals">
      {([
        ['Subtotal', money(quote.subtotal_paise)], ['Discount', money(quote.discount_paise)],
        [`Tax (${quote.tax_bps / 100}%)`, money(quote.tax_paise)], [quote.pricing_basis==='configured'?'Confirmed price':'Final quotation', money(quote.total_paise)],
        [`Advance (${quote.advance_bps / 100}%)`, money(quote.advance_paise)], ['Remaining balance', money(quote.remaining_paise)],
        ...(admin ? [['Internal production cost', money(quote.internal_total_paise)]] : []),
      ]).map(([label, value]) => <div key={label}><dt>{label}</dt><dd>{value}</dd></div>)}
    </dl>
    {quote.terms && <><h4>Terms and conditions</h4><p className="studio-preserve-lines">{quote.terms}</p></>}
    {quote.customer_decision_at && <p>Customer decision recorded {dateLabel(quote.customer_decision_at, true)}.</p>}
    {quote.customer_comment && <p className="studio-preserve-lines">{quote.customer_comment}</p>}
  </article>
}

function QuoteEditor({ quote, defaults, busy, onClose, onSave }: {
  quote?: Quote; defaults?: { quotation_valid_days: number; default_advance_bps: number; default_quotation_terms: string }
  busy: boolean; onClose: () => void; onSave: (value: Json) => void
}) {
  const [lines, setLines] = useState<EditLine[]>(() => quote?.items.map((item) => ({
    key: item.id ?? newRequestId(), component: item.component, description: item.description,
    quantity: String(item.quantity), selling: rupees(item.unit_price_paise), internal: rupees(item.unit_internal_paise),
  })) ?? [newLine()])
  const [error, setError] = useState<unknown>()
  const estimatedExpiry = () => {
    const date = new Date(`${todayInIndia()}T00:00:00Z`)
    date.setUTCDate(date.getUTCDate() + (defaults?.quotation_valid_days ?? 14))
    return date.toISOString().slice(0, 10)
  }
  function update(key: string, patch: Partial<EditLine>) {
    setLines(current => current.map(line => line.key === key ? { ...line, ...patch } : line))
  }
  function save(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    setError(undefined)
    const values = new FormData(event.currentTarget)
    const field = (name: string) => String(values.get(name) ?? '')
    try {
      onSave({
        quote_id: quote?.id ?? null, updated_at: quote?.updated_at ?? null, valid_until: field('valid_until'),
        estimated_delivery: field('delivery'), production_days: Number(field('duration')), discount_paise: paise(field('discount') || '0'),
        tax_bps: paise(field('tax') || '0'), advance_bps: paise(field('advance') || '0'), terms: field('terms'),
        items: lines.map(line => ({ component: line.component, description: line.description, quantity: Number(line.quantity),
          unit_price_paise: paise(line.selling), unit_internal_paise: paise(line.internal || '0') })),
      })
    } catch (reason) { setError(reason) }
  }
  return <form className="studio-management-form" onSubmit={save}>
    <fieldset disabled={busy} className="studio-reset-fieldset">
      <h3>{quote ? `Edit ${quote.number}` : 'Prepare quotation'}</h3>
      {lines.map((line, index) => <div className="studio-quote-line" key={line.key}>
        <label>Charge<select value={line.component} onChange={(event) => update(line.key, { component: event.target.value as Charge })}>
          {components.map((component) => <option key={component} value={component}>{chargeLabel(component)}</option>)}
        </select></label>
        <label>Description<input required maxLength={240} value={line.description} onChange={(event) => update(line.key, { description: event.target.value })}/></label>
        <label>Quantity<input required type="number" min={1} max={100000} step={1} value={line.quantity}
          onChange={(event) => update(line.key, { quantity: event.target.value })}/></label>
        <label>Unit selling price (₹)<input required type="number" min={0} step=".01" value={line.selling}
          onChange={(event) => update(line.key, { selling: event.target.value })}/></label>
        <label>Unit production cost (₹)<input type="number" min={0} step=".01" value={line.internal}
          onChange={(event) => update(line.key, { internal: event.target.value })}/></label>
        <button type="button" className="admin-button" disabled={lines.length===1} aria-label={`Remove line ${index + 1}`}
          onClick={() => setLines(lines.filter((item) => item.key !== line.key))}>Remove</button>
      </div>)}
      <button type="button" className="admin-button" disabled={lines.length >= 100} onClick={() => setLines([...lines, newLine()])}>Add line item</button>
      <div className="studio-management-fields">
        <label>Quotation date<input readOnly value={quote?.quotation_date ?? todayInIndia()}/></label>
        <label>Valid until<input name="valid_until" type="date" required defaultValue={quote?.valid_until ?? estimatedExpiry()}/></label>
        <label>Production days<input name="duration" type="number" min={1} max={730} required defaultValue={quote?.production_days ?? 14}/></label>
        <label>Estimated delivery date<input name="delivery" type="date" defaultValue={quote?.estimated_delivery ?? ''}/></label>
        <label>Discount (₹)<input name="discount" type="number" min={0} step=".01" defaultValue={rupees(quote?.discount_paise ?? 0)}/></label>
        <label>Tax (%)<input name="tax" type="number" min={0} max={100} step=".01" defaultValue={(quote?.tax_bps ?? 0) / 100}/></label>
        <label>Advance (%)<input name="advance" type="number" min={0} max={100} step=".01"
          defaultValue={(quote?.advance_bps ?? defaults?.default_advance_bps ?? 5000) / 100}/></label>
      </div>
      <label>Terms and conditions<textarea name="terms" maxLength={6000} defaultValue={quote?.terms ?? defaults?.default_quotation_terms ?? ''}/></label>
      <p>Save the draft to calculate and preview the quotation, advance and balance.</p>
      <ErrorText error={error}/>
      <div className="studio-management-actions">
        <button type="submit" className="admin-button primary">Save draft quotation</button>
        <button type="button" className="admin-button" onClick={onClose}>Cancel</button>
      </div>
    </fieldset>
  </form>
}

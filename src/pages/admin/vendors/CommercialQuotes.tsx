import { newRequestId } from '../../../lib/requestId'
import { useRef, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Link, useNavigate, useParams, useSearchParams } from 'react-router-dom'
import { commercialQuoteKey, commercialQuotes, type CommercialDetail, type CommercialLine, type CommercialVersion, type QuoteCommand } from '../../../services/commercialQuotes'
import { vendorAdmin } from '../../../services/vendorAdmin'
import type { Json } from '../../../types/database.types'
import { vendorDate } from './format'
import { CommercialQuoteDocument } from './CommercialQuoteDocument'
import { CommercialQuoteEditor } from './CommercialQuoteEditor'
import { supplyMoney } from './commercialQuoteMoney'
import { VendorDialog, VendorEmpty, VendorHeading, VendorLoading, VendorPager, VendorRefresh, VendorStatusBadge, VendorTable } from './shared'

const base = '/admin/vendors/quotations'
const tabs = [
  ['all', 'All quotations'], ['received', 'Received'], ['sent', 'Sent'], ['draft', 'Drafts'],
  ['awaiting_vendor_response', 'Awaiting Vendor response'], ['awaiting_admin_response', 'Awaiting Admin response'],
  ['revision_requested', 'Revision requested'], ['accepted', 'Accepted'], ['rejected', 'Rejected'], ['closed', 'Expired or withdrawn'],
] as const
const label = (value: string) => value.replaceAll('_', ' ')
const party = (value: string | null) => value === 'admin' ? 'Admin' : value === 'vendor' ? 'Vendor' : '—'

function useCommand(onSaved?: (id: string) => void) {
  const client = useQueryClient()
  const last = useRef<{ input: string; request: string } | null>(null)
  return useMutation({
    mutationFn: (input: QuoteCommand) => {
      const data = JSON.stringify(input)
      if (last.current?.input !== data) last.current = { input: data, request: newRequestId() }
      return commercialQuotes.command(input, last.current.request)
    },
    onSuccess: async response => {
      last.current = null
      await client.invalidateQueries({ queryKey: commercialQuoteKey })
      if (response.assignment_id) {
        await Promise.all(['catalog-assignment-detail', 'catalog-assignments', 'catalogue-sources', 'products', 'inventory']
          .map(key => client.invalidateQueries({ queryKey: ['admin', key] })))
      }
      onSaved?.(response.id)
    },
  })
}

function CommercialList() {
  const [params, setParams] = useSearchParams()
  const [search, setSearch] = useState(params.get('q') ?? '')
  const selected = params.get('tab')
  const tab = tabs.find(item => item[0] === selected)?.[0] ?? 'all'
  const page = Math.min(100000, Math.max(1, Math.floor(Number(params.get('page')) || 1)))
  const supplier = params.get('vendor')
  const filters = { tab, supplier, search: (params.get('q') ?? '').slice(0, 120),
    from_date: params.get('from'), to_date: params.get('to'), page_number: page }
  const list = useQuery({ queryKey: [...commercialQuoteKey, 'list', filters], queryFn: () => commercialQuotes.list(filters), retry: false })
  const vendors = useQuery({ queryKey: [...commercialQuoteKey, 'vendor-filter'], queryFn: () => vendorAdmin.list({ page_size: 100 }), retry: false })
  function update(name: string, value: string) {
    const next = new URLSearchParams(params)
    if (value) next.set(name, value)
    else next.delete(name)
    if (name !== 'page') next.delete('page')
    setParams(next)
  }
  return <>
    <VendorHeading title="Commercial quotations" detail="Negotiate unit supply terms for the Factory1800 catalogue.">
      <div className="admin-vendor-actions"><Link className="admin-button primary" to={`${base}/new`}>Create quotation</Link>
        <VendorRefresh refresh={() => void list.refetch()} fetching={list.isFetching}/></div>
    </VendorHeading>
    <div className="admin-vendor-actions">
      <Link className="admin-button" to="/admin/custom-studio/quotations">Custom Studio quotations</Link>
      <Link className="admin-button" to={`${base}/legacy`}>Legacy custom-request quotes</Link>
    </div>
    <div className="admin-dataset-filters admin-commercial-filters">
      <form className="admin-vendor-actions" onSubmit={event => { event.preventDefault(); update('q', search.trim()) }}>
        <label className="admin-field">Search quotations<input maxLength={120} placeholder="Reference, vendor, product or SKU" value={search}
          onChange={event => setSearch(event.target.value)}/></label><button type="submit" className="admin-button">Search</button>
      </form>
      <label className="admin-field">Vendor<select value={supplier ?? ''} onChange={event => update('vendor', event.target.value)}>
        <option value="">All vendors</option>
        {supplier && !vendors.data?.rows.some(row => row.id === supplier) &&
          <option value={supplier}>{list.data?.rows[0]?.vendor_name ?? 'Selected vendor'}</option>}
        {vendors.data?.rows.map(row => <option key={row.id} value={row.id}>{row.store_name}</option>)}
      </select></label>
      <label className="admin-field">Quotation date from<input type="date" value={filters.from_date ?? ''} onChange={event => update('from', event.target.value)}/></label>
      <label className="admin-field">Quotation date through<input type="date" value={filters.to_date ?? ''} onChange={event => update('to', event.target.value)}/></label>
    </div>
    <nav className="admin-vendor-actions" aria-label="Quotation status">
      {tabs.map(([key, text]) => <button type="button" key={key} aria-pressed={tab === key} className={`admin-button ${tab === key ? 'primary' : ''}`}
        onClick={() => update('tab', key)}>{text}{list.data && ` (${list.data.counts[key] ?? 0})`}</button>)}
    </nav>
    {list.isPending && <VendorLoading/>}
    {(list.error || vendors.error) && <p role="alert" className="admin-error">{(list.error ?? vendors.error)?.message}</p>}
    {list.data && <>
      {list.data.rows.length ? <VendorTable columns={['Quotation', 'Vendor', 'Initiated by', 'Latest offer by', 'Date', 'Status']}>
        {list.data.rows.map(row => <tr key={row.id}>
          <td><Link to={`${base}/${row.id}`}>{row.reference}</Link>{row.subject && <div>{row.subject}</div>}</td>
          <td>{row.vendor_name}</td><td>{party(row.initiator)}</td><td>{party(row.latest_author)}</td>
          <td>{vendorDate(row.quote_date)}</td><td><VendorStatusBadge status={row.state}/></td>
        </tr>)}
      </VendorTable> : <VendorEmpty>No commercial quotations match these filters.</VendorEmpty>}
      <VendorPager page={page} total={list.data.count} change={next => update('page', String(next))}/>
    </>}
  </>
}

function NewQuote() {
  const navigate = useNavigate()
  const command = useCommand(id => navigate(`${base}/${id}`))
  return <>
    <VendorHeading title="Create commercial quotation"><Link className="admin-button" to={base}>Back to quotations</Link></VendorHeading>
    <CommercialQuoteEditor reference="New quotation" busy={command.isPending} failure={command.error?.message}
      submit={(supplier, action, body) => command.mutate({ target: null, supplier, action, expected_revision: 0, expected_version: null, body })}/>
  </>
}

const lineIdentity = (item: CommercialLine) => `${item.catalogue_id ?? item.submission_id}:${item.variant_id ?? ''}`

function CompareVersions({ reference, versions }: { reference: string; versions: CommercialVersion[] }) {
  const [left, setLeft] = useState(versions[1]?.id ?? '')
  const [right, setRight] = useState(versions[0]?.id ?? '')
  const a = versions.find(item => item.id === left)
  const b = versions.find(item => item.id === right)
  const old = new Map(a?.lines.map(line => [lineIdentity(line), line]))
  const changes = b?.lines.flatMap(line => {
    const prior = old.get(lineIdentity(line))
    if (!prior) return [`${line.snapshot_name}: added`]
    const fields = [
      prior.unit_price_paise !== line.unit_price_paise && `price ${supplyMoney(prior.unit_price_paise)} → ${supplyMoney(line.unit_price_paise)}`,
      prior.preparation_days !== line.preparation_days && `preparation ${prior.preparation_days} → ${line.preparation_days} days`,
      prior.reference_quantity !== line.reference_quantity && `reference quantity ${prior.reference_quantity} → ${line.reference_quantity}`,
      prior.customization !== line.customization && 'customization changed', prior.notes !== line.notes && 'line notes changed',
    ].filter(Boolean)
    return fields.length ? [`${line.snapshot_name}: ${fields.join(', ')}`] : []
  }) ?? []
  if (a && b) {
    for (const line of a.lines) if (!b.lines.some(item => lineIdentity(item) === lineIdentity(line))) changes.push(`${line.snapshot_name}: removed`)
    if (a.terms !== b.terms || a.tax_terms !== b.tax_terms || a.shared_notes !== b.shared_notes || a.valid_until !== b.valid_until) {
      changes.push('Shared terms, notes or validity changed.')
    }
  }
  return <details className="admin-panel admin-vendor-panel"><summary>Compare versions</summary>
    <div className="admin-form">
      <label className="admin-field">Earlier version<select value={left} onChange={event => setLeft(event.target.value)}>
        {versions.map(item => <option key={item.id} value={item.id}>Version {item.number}</option>)}</select></label>
      <label className="admin-field">Comparison version<select value={right} onChange={event => setRight(event.target.value)}>
        {versions.map(item => <option key={item.id} value={item.id}>Version {item.number}</option>)}</select></label>
    </div>
    {changes.length > 0 && <ul>{changes.map((change, index) => <li key={index}>{change}</li>)}</ul>}
    <div className="admin-commercial-compare">
      {a && <CommercialQuoteDocument reference={reference} version={a} accepted={false}/>}
      {b && <CommercialQuoteDocument reference={reference} version={b} accepted={false}/>}
    </div>
  </details>
}

function ApplyTerms({ data, line, close, apply, busy, error }: {
  data: CommercialDetail; line: CommercialLine; close: () => void; apply: (body: Json) => void; busy: boolean; error?: string
}) {
  const [selected, setSelected] = useState('')
  const context = useQuery({ queryKey: [...commercialQuoteKey, 'application', data.id, line.id],
    queryFn: () => commercialQuotes.application(data.id, line.id), retry: false })
  const product = context.data?.products.find(item => item.id === selected)
  const current = product?.current_assignment
  return <VendorDialog title="Apply agreed terms" close={close} wide busy={busy}>
    <form onSubmit={event => {
      event.preventDefault()
      if (product && !product.has_variant_terms && !context.data?.variant_specific) apply({ line_id: line.id, product_id: product.id, expected_assignment_id: current?.id ?? null })
    }}>
      <p>{data.reference} · {line.snapshot_name} · {data.vendor_name}</p>
      <p>Accepted version {data.versions.find(item => item.id === data.accepted_version)?.number} · {supplyMoney(line.unit_price_paise)} per unit ·
        {' '}{line.preparation_days} preparation days · {line.customization ? 'Customization available' : 'Standard supply'}</p>
      {context.isPending && <VendorLoading/>}
      {context.data?.variant_specific ? <p>Variant-specific terms cannot be applied to the product-wide assignment.</p> : context.data && <>
        {context.data.products.length ? <label className="admin-field">Intended catalogue product<select value={selected} required onChange={event => setSelected(event.target.value)}>
          <option value="">Select catalogue product</option>{context.data.products.map(item => <option key={item.id} value={item.id}>{item.name}</option>)}
        </select></label> : <p>Link the exact approved dataset version to an eligible curated catalogue product first.</p>}
        {line.submission_id && <Link to={`/admin/vendors/products/${line.submission_id}`}>Open source dataset and catalogue links</Link>}
        {product && <p>{current ? `Current assignment: ${current.vendor_name} · ${supplyMoney(current.price_paise)} · ${current.preparation_days} days · ${current.customization ? 'Customization' : 'Standard supply'} · ${current.confirmed_at ? 'Confirmed' : 'Awaiting confirmation'}` : 'No active assignment.'}</p>}
        {product?.has_variant_terms && <p>This product also has variant-specific terms in the accepted version. A product-wide assignment cannot represent them.</p>}
        <p>Changed terms or a new supplier require catalogue stock confirmation. Identical terms retain the existing confirmation.</p>
      </>}
      {(error || context.error) && <p role="alert" className="admin-error">{error ?? context.error?.message}</p>}
      <div className="admin-actions"><button type="button" className="admin-button" onClick={close}>Cancel</button>
        <button type="submit" className="admin-button primary" disabled={!product || product.has_variant_terms || busy || context.data?.variant_specific}>Apply agreed terms</button></div>
    </form>
  </VendorDialog>
}

const decisions: Record<string, string> = {
  accept: 'Accept latest offer', reject: 'Reject with reason', request_revision: 'Request revision', withdraw: 'Withdraw offer',
}

function DetailQuote({ data }: { data: CommercialDetail }) {
  const [edit, setEdit] = useState(false)
  const [decision, setDecision] = useState('')
  const [reason, setReason] = useState('')
  const [application, setApplication] = useState<CommercialLine | null>(null)
  const [selected, setSelected] = useState<string | null>(null)
  const command = useCommand(() => { setEdit(false); setDecision(''); setApplication(null) })
  const sent = data.versions.filter(item => item.sent_at)
  const latest = sent.find(item => item.id === data.latest_version)
  const draft = data.versions.find(item => !item.sent_at)
  const shown = sent.find(item => item.id === selected) ?? latest
  const accepted = sent.find(item => item.id === data.accepted_version)
  const awaiting = data.state === 'awaiting_admin_response' || data.state === 'awaiting_vendor_response'
  const adminCanEdit = data.supplier_operational && (data.response_party === 'admin' || (data.state === 'draft' && data.initiator === 'admin'))
  const actions = !data.supplier_operational ? [] : [
    ...(data.state === 'awaiting_admin_response' ? ['request_revision', ...(data.offer_eligible ? ['accept'] : []), 'reject'] : []),
    ...((awaiting || data.state === 'revision_requested' || data.state === 'draft') &&
      (data.latest_author ?? data.initiator) === 'admin' ? ['withdraw'] : []),
  ]
  function submit(action: string, body: Json) {
    command.mutate({ target: data.id, supplier: data.vendor_id, action, expected_revision: data.revision,
      expected_version: data.accepted_version ?? data.latest_version, body })
  }
  return <>
    <VendorHeading title={data.reference} detail={data.vendor_name}><Link to={base} className="admin-button">Back to quotations</Link></VendorHeading>
    <section className="admin-panel admin-vendor-panel">
      <header><h2>{latest?.subject ?? draft?.subject ?? 'Commercial quotation'}</h2><VendorStatusBadge status={data.state}/></header>
      <p><Link to={`/admin/vendors/${data.vendor_id}`}>{data.vendor_name}</Link> · Initiator {party(data.initiator)} · Latest offer {party(data.latest_author)}
        {data.response_party && ` · Response due from ${party(data.response_party)}`}</p>
      {!data.supplier_operational && <p>Supplier approval is required before offers or assignment changes can continue.</p>}
      {awaiting && !data.offer_eligible && <p>The offered product, approved source or assignment changed. Request a revised offer.</p>}
      <div className="admin-vendor-actions">
        {adminCanEdit && !edit && <button type="button" className="admin-button primary" onClick={() => { command.reset(); setEdit(true) }}>
          {draft ? 'Edit draft' : data.state === 'revision_requested' ? 'Prepare revised offer' : 'Create counteroffer'}
        </button>}
        {actions.map(action => <button type="button" key={action} className="admin-button"
          onClick={() => { command.reset(); setReason(''); setDecision(action) }}>{decisions[action]}</button>)}
      </div>
    </section>
    {edit && <CommercialQuoteEditor initial={draft ?? latest} vendor={data.vendor_id} vendorName={data.vendor_name}
      reference={data.reference} busy={command.isPending} failure={command.error?.message} close={() => setEdit(false)}
      submit={(_supplier, action, body) => submit(action, body)}/>}
    {shown && <section className="admin-panel admin-vendor-panel">
      <header><h2>Sent offers</h2><Link className="admin-button" to={`${base}/${data.id}/print/${shown.id}`} target="_blank" rel="noopener">Printable quotation</Link></header>
      <label className="admin-field">Offer version<select value={shown.id} onChange={event => setSelected(event.target.value)}>
        {sent.map(item => <option value={item.id} key={item.id}>Version {item.number} · {party(item.author_party)} · {vendorDate(item.sent_at)}
          {item.id === data.accepted_version ? ' · Accepted' : ''}</option>)}
      </select></label>
      <CommercialQuoteDocument reference={data.reference} version={shown} accepted={shown.id === data.accepted_version}/>
      {shown.internal_note && <section><h3>Internal Admin notes</h3><p className="admin-commercial-text">{shown.internal_note}</p></section>}
    </section>}
    {sent.length > 1 && <CompareVersions reference={data.reference} versions={sent}/>}
    {accepted && <section className="admin-panel admin-vendor-panel">
      <header><h2>Accepted version {accepted.number} · Assignment application</h2></header>
      <ul>{accepted.lines.map(line => {
        const applied = data.applications.find(item => item.line_id === line.id)
        return <li key={line.id}>{line.snapshot_name} · {supplyMoney(line.unit_price_paise)} per unit{' '}
          {applied ? <Link to={`/admin/vendors/assignments?assign=${applied.product_id}`}>Applied {vendorDate(applied.applied_at)} · assignment {applied.assignment_id}</Link>
            : line.variant_id ? <span>Variant-specific terms. Product-wide assignment application is unavailable.</span>
              : <button className="admin-button" disabled={!data.supplier_operational} onClick={() => { command.reset(); setApplication(line) }}>Apply agreed terms</button>}</li>
      })}</ul>
    </section>}
    <section className="admin-panel admin-vendor-panel"><header><h2>Negotiation activity</h2></header>
      {data.events.length ? <VendorTable columns={['Event', 'Party', 'Version', 'Date', 'Reason']}>
        {data.events.map(item => <tr key={item.id}><td>{label(item.action)}</td><td>{party(item.actor_party)}</td>
          <td>{sent.find(version => version.id === item.version_id)?.number ?? '—'}</td>
          <td>{vendorDate(item.created_at)}</td><td className="admin-commercial-text">{item.reason ?? '—'}</td></tr>)}
      </VendorTable> : <VendorEmpty>No sent offer activity yet.</VendorEmpty>}
    </section>
    {decision && <VendorDialog title={decisions[decision]} close={() => setDecision('')} busy={command.isPending}>
      <form onSubmit={event => { event.preventDefault(); submit(decision, { reason: reason.trim() }) }}>
        {decision === 'accept' ? <p>Accept version {latest?.number} for future assignment review?</p> :
          <label className="admin-field">Shared reason<textarea value={reason} onChange={event => setReason(event.target.value)}
            required minLength={3} maxLength={2000}/></label>}
        {command.error && <p role="alert" className="admin-error">{command.error.message}</p>}
        <div className="admin-actions">
          <button type="button" className="admin-button" onClick={() => setDecision('')}>Cancel</button>
          <button type="submit" className="admin-button primary" disabled={command.isPending}>{decisions[decision]}</button>
        </div>
      </form>
    </VendorDialog>}
    {application && <ApplyTerms data={data} line={application} close={() => setApplication(null)} busy={command.isPending}
      apply={body => submit('apply', body)} error={command.error?.message}/>}
  </>
}

function CommercialRecord({ print }: { print: boolean }) {
  const { id = '', version = '' } = useParams()
  const detail = useQuery({ queryKey: [...commercialQuoteKey, 'detail', id], queryFn: () => commercialQuotes.detail(id), retry: false })
  if (detail.isPending) return <VendorLoading/>
  if (detail.error) return <p className="admin-error" role="alert">{detail.error.message}</p>
  if (!detail.data) return null
  if (print) {
    const offer = detail.data.versions.find(item => item.id === version && item.sent_at)
    return offer ? <div className="admin-commercial-print">
      <div className="admin-vendor-actions"><Link to={`${base}/${id}`}>Back to quotation</Link>
        <button type="button" className="admin-button" onClick={() => window.print()}>Print or save PDF</button></div>
      <CommercialQuoteDocument reference={detail.data.reference} version={offer} accepted={offer.id === detail.data.accepted_version}
        status={offer.id === detail.data.latest_version ? label(detail.data.state) : 'Superseded'}/>
    </div> : <p role="alert">This sent version is unavailable.</p>
  }
  return <><VendorRefresh refresh={() => void detail.refetch()} fetching={detail.isFetching}/><DetailQuote data={detail.data}/></>
}

export default function CommercialQuotes({ mode = 'list' }: { mode?: 'list' | 'new' | 'detail' | 'print' }) {
  if (mode === 'new') return <NewQuote/>
  if (mode === 'detail' || mode === 'print') return <CommercialRecord print={mode === 'print'}/>
  return <CommercialList/>
}

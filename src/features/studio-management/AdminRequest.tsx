import { useState, type FormEvent, type ReactNode } from 'react'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { Link, useParams, useSearchParams } from 'react-router-dom'
import { isStudioId } from '../custom-studio/draft'
import { studioFieldDisplayValue } from '../custom-studio/config'
import { studioOrdersKey, studioAttachmentUrl, type StudioAttachment, type StudioRequestDetail } from '../custom-studio/api'
import { managementKey, managementPath, studioManagement, type Workflow } from './api'
import { budget, dateLabel, money, paise, rupees } from './format'
import { AdminHeader, AdminSection, ErrorText, Status } from './shared'
import { useTask } from './useTask'
import { Conversation } from './Conversation'
import { QuotePanel } from './QuotePanel'
import { DesignPanel } from './DesignPanel'
import { RequestManufacturing } from '../studio-manufacturing/AdminManufacturing'
import { manufacturing, manufacturingKey } from '../studio-manufacturing/api'
import { ProductionDesk } from '../studio-manufacturing/ProductionDesk'
import { commerceKey, studioCommerce } from '../studio-commerce/api'
import { OrderCommerce } from '../studio-commerce/OrderCommerce'
import './management.css'

type Tab = 'brief' | 'quotations' | 'designs' | 'communication' | 'manufacturing' | 'production'
const tabs: [Tab, string][] = [['brief','Request details'],['quotations','Quotations'],['designs','Design approvals'],
  ['communication','Communication'],['manufacturing','Manufacturing'],['production','Production']]
export default function AdminRequest() {
  const { id = '' } = useParams()
  const client = useQueryClient()
  const [search,setSearch] = useSearchParams()
  const tab = tabs.find(([value]) => value===search.get('tab'))?.[0] ?? 'brief'
  const request = useQuery({ queryKey: [...managementKey,'request',id], queryFn: () => studioManagement.request(id), enabled: isStudioId(id), retry: false })
  const workflow = useQuery({ queryKey: [...managementKey,'workflow',id], queryFn: () => studioManagement.workflow(id), enabled: isStudioId(id), retry: false })
  async function refresh() {
    await Promise.all([client.invalidateQueries({ queryKey: managementKey }), client.invalidateQueries({ queryKey: studioOrdersKey }),
      client.invalidateQueries({ queryKey: manufacturingKey }), client.invalidateQueries({ queryKey: commerceKey })])
  }
  if (!isStudioId(id)) return <p role="alert">Invalid Custom Studio request.</p>
  const error = request.error ?? workflow.error
  if (error) return <><AdminHeader title="Request unavailable"><Link className="admin-button" to={`${managementPath}/requests`}>All requests</Link></AdminHeader>
    <ErrorText error={error}/><button type="button" className="admin-button" onClick={() => void refresh()}>Retry</button></>
  if (!request.data || !workflow.data) return <p role="status">Loading request details…</p>
  const r = request.data
  const w = workflow.data
  return <>
    <AdminHeader title={r.reference ?? 'Customisation request'}>
      <Status value={r.status}/><Link className="admin-button" to={`${managementPath}/requests`}>All requests</Link>
    </AdminHeader>
    <p className="studio-request-intro">{r.product_name} · {r.contact_name} · Submitted {dateLabel(r.submitted_at,true)}</p>
    <nav className="studio-management-tabs" aria-label="Custom Studio request sections">
      {tabs.map(([value,label]) => <button type="button" key={value} aria-pressed={tab === value}
        onClick={() => setSearch(value==='brief'?{}:{tab:value},{replace:true})}>{label}{value === 'communication' && w.messages.some(message => message.unread) ? ' · Unread' : ''}</button>)}
    </nav>
    {tab === 'brief' && <>
      <RequestActions request={r} refresh={refresh} />
      <RequestBrief request={r}/>
      <AdminSection title="Status history"><ul className="studio-management-history">{[...r.customisation_status_history].sort((a,b) => b.created_at.localeCompare(a.created_at)).map(item =>
        <li key={item.id}><Status value={item.status}/> <time dateTime={item.created_at}>{dateLabel(item.created_at,true)}</time></li>)}</ul></AdminSection>
      <AdminSection title="Audit trail">
        {!w.events.length && <p>No administrative actions recorded.</p>}
        <ul className="studio-management-history">{w.events.map(item => <li key={item.id}>
          <strong>{item.operation.replaceAll('_',' ')}</strong> · <time dateTime={item.created_at}>{dateLabel(item.created_at,true)}</time>
          <details><summary>Audit details</summary><p>Actor {item.actor_id}</p><pre>{JSON.stringify(item.details,null,2)}</pre></details>
        </li>)}</ul>
      </AdminSection>
    </>}
    {tab === 'quotations' && <QuotePanel id={id} status={r.status} quotes={w.quotes} admin categoryId={r.category_id} refresh={refresh}/>}
    {tab === 'designs' && <DesignPanel request={id} status={r.status} designs={w.designs} admin categoryId={r.category_id} refresh={refresh}/>}
    {tab === 'communication' && <><Conversation request={id} status={r.status} messages={w.messages} refresh={refresh}/>
      <InternalNotes request={id} workflow={w} refresh={refresh}/></>}
    {tab === 'manufacturing' && <RequestManufacturing request={r} refresh={refresh} configuredPrice={w.quotes.some(quote=>quote.pricing_basis==='configured'&&['sent','accepted'].includes(quote.status))}/>}
    {tab === 'production' && <Production request={r} workflow={w} refresh={refresh}/>}
  </>
}

function BriefFields({ fields }: { fields: [string, ReactNode][] }) {
  return <dl className="studio-brief-fields">{fields.map(([label,value], index) => <div key={`${label}-${index}`}>
    <dt>{label}</dt><dd>{value || (value===0 ? 0 : '—')}</dd>
  </div>)}</dl>
}
function readable(value: unknown): string {
  if (typeof value === 'boolean') return value ? 'Yes' : 'No'
  if (Array.isArray(value)) return value.map((item) => typeof item === 'object' && item ? String(item.filename ?? '') : String(item)).join(', ')
  if (value == null) return ''
  return typeof value === 'object' ? JSON.stringify(value) : String(value)
}

function PhaseTwoFile({ file }: { file: StudioAttachment }) {
  const { busy, error, run } = useTask()
  const preview = useQuery({ queryKey: [...managementKey,'customer-reference',file.id],
    queryFn: () => studioAttachmentUrl(file), enabled: file.mime_type.startsWith('image/'), staleTime: 40000, gcTime: 60000, retry: false })
  return <li>
    {preview.data && <img src={preview.data} alt={file.filename} referrerPolicy="no-referrer" loading="lazy" />}
    <button type="button" className="text-link" disabled={busy} onClick={() => void run(async () => {
      const link = document.createElement('a')
      link.href = await studioAttachmentUrl(file, true)
      link.rel = 'noopener noreferrer'
      link.click()
    })}>{file.filename}</button>
    <ErrorText error={error ?? preview.error}/>
  </li>
}

function RequestBrief({ request: r }: { request: StudioRequestDetail }) {
  const responses = (section: string): [string,string][] => r.customisation_responses.filter(item => item.section===section)
    .map(item => [item.definition.label, readable(studioFieldDisplayValue(item.definition, item.value))])
  const attachments = r.customisation_attachments?.filter(file => !file.cleanup_pending) ?? []
  return <>
    <div className="studio-management-columns">
      <AdminSection title="Customer"><BriefFields fields={[
        ['Name',r.contact_name],['Email',r.contact_email],['Phone',r.contact_phone],['Delivery PIN',r.delivery_pin],
      ]}/></AdminSection>
      <AdminSection title="Product and delivery"><BriefFields fields={[
        ['Product',r.product_id ? <Link to={`/admin/products/${r.product_id}`}>{r.product_name}</Link> : r.product_name],
        ['Customisation type',r.customisation_type],['Category',r.category_label],['Subcategory',r.subcategory],['Quantity',r.quantity],
        ['Expected budget',budget(r.min_budget_paise,r.max_budget_paise)],['Required delivery',dateLabel(r.delivery_date)],
        ['Occasion',r.design_specifications.occasion],['Occasion date',dateLabel(r.occasion_date)],['Instructions',r.instructions],
      ]}/></AdminSection>
      <AdminSection title="Design specifications"><BriefFields fields={[
        ...responses('design'),['Reference notes',r.design_specifications.references],['Latest authorised amendment',r.design_specifications.amendment],
      ]}/></AdminSection>
      <AdminSection title="Measurements"><BriefFields fields={[
        ['Sizing method',r.customer_measurements?.sizing_method],['Standard size',r.customer_measurements?.standard_size],
        ['Unit',r.customer_measurements?.unit], ...responses('measurements'),
        ['Additional measurements',readable(r.customer_measurements?.measurements.additional)],
      ]}/></AdminSection>
    </div>
    <AdminSection title="Customer references">{attachments.length ? <ul className="studio-workflow-files">{attachments.map(file =>
      <PhaseTwoFile key={file.id} file={file}/>)}</ul> : <p>No reference files were submitted.</p>}</AdminSection>
  </>
}

const requestActions = {
  review: 'Start review', information: 'Request additional information', specifications: 'Amend specifications',
  reject_request: 'Reject request', cancel: 'Cancel request',
} as const
type RequestAction = keyof typeof requestActions
function RequestActions({ request, refresh }: { request: StudioRequestDetail; refresh: () => Promise<unknown> }) {
  const [action, setAction] = useState<RequestAction>()
  const { busy, error, run } = useTask()
  const status = request.status
  const options: RequestAction[] = [
    ...(['submitted','additional_information_required','quotation_rejected'].includes(status) ? ['review' as const] : []),
    ...(['submitted','under_review','additional_information_required'].includes(status) ? ['information' as const] : []),
    ...(['submitted','under_review','additional_information_required','quotation_rejected'].includes(status) ? ['specifications' as const] : []),
    ...(['submitted','under_review','additional_information_required','quotation_prepared','quotation_sent','quotation_rejected'].includes(status) ? ['reject_request' as const] : []),
    ...(!['cancelled','rejected','completed','closed','in_production'].includes(status) ? ['cancel' as const] : []),
  ]
  if (!options.length) return null
  return <AdminSection title="Request actions">
    <div className="studio-management-actions">{options.map(value => <button key={value} type="button" className="admin-button"
      disabled={busy} onClick={() => setAction(value)}>{requestActions[value]}</button>)}</div>
    {action && <form key={action} className="studio-management-form studio-decision" onSubmit={event => {
      event.preventDefault()
      const fields = new FormData(event.currentTarget)
      void run(async () => {
        await studioManagement.action(request.id,action,{ note: String(fields.get('note')??''),
          quantity: fields.get('quantity') == null ? null : Number(fields.get('quantity')),
          delivery_date: String(fields.get('date')??'') })
        setAction(undefined)
        await refresh()
      })
    }}>
      <h3>{requestActions[action]}</h3>
      {action==='specifications' && <div className="studio-management-fields">
        <label>Quantity<input type="number" name="quantity" min={1} step={1} defaultValue={request.quantity??1} required/></label>
        <label>Required delivery date<input type="date" name="date" defaultValue={request.delivery_date??''}/></label>
      </div>}
      {action!=='review' && <label>{action==='specifications' ? 'Authorised changes and reason' : 'Reason or message'}
        <textarea name="note" required={action!=='cancel' || status==='confirmed'} maxLength={action==='specifications'?2000:6000}/>
      </label>}
      <div className="studio-management-actions"><button type="submit" className="admin-button primary" disabled={busy}>Confirm</button>
        <button type="button" className="admin-button" disabled={busy} onClick={() => setAction(undefined)}>Dismiss</button></div>
    </form>}
    <ErrorText error={error}/>
  </AdminSection>
}

function InternalNotes({ request, workflow, refresh }: { request: string; workflow: Workflow; refresh: () => Promise<unknown> }) {
  const [note, setNote] = useState('')
  const { busy, error, run } = useTask()
  return <AdminSection title="Internal notes">
    <ul className="studio-message-list">{workflow.notes.map(item => <li key={item.id}>
      <time dateTime={item.created_at}>{dateLabel(item.created_at,true)}</time><p className="studio-preserve-lines">{item.body}</p></li>)}</ul>
    <form className="studio-management-form" onSubmit={(event: FormEvent<HTMLFormElement>) => {
      event.preventDefault()
      void run(async () => { await studioManagement.action(request,'note',{note}); setNote(''); await refresh() })
    }}>
      <label>Add an internal note<textarea required maxLength={6000} value={note} onChange={event => setNote(event.target.value)}/></label>
      <button type="submit" className="admin-button" disabled={busy || !note.trim()}>Save internal note</button>
    </form><ErrorText error={error}/>
  </AdminSection>
}

function Production({ request, workflow, refresh }: { request: StudioRequestDetail; workflow: Workflow; refresh: () => Promise<unknown> }) {
  const [confirm, setConfirm] = useState<'await_payment'|'confirm_payment'|'start_production'|null>(null)
  const { busy,error,run } = useTask()
  const quote = workflow.quotes.find(item => item.status==='accepted')
  const design = workflow.designs.find(item => item.sent_at)
  const order = workflow.production
  const commerce = useQuery({ queryKey:[...commerceKey,'admin',request.id], queryFn:()=>studioCommerce.detail(request.id),retry:false })
  const production = useQuery({ queryKey: [...manufacturingKey,'admin',request.id],
    queryFn: () => manufacturing.admin(request.id), enabled: Boolean(order), retry: false })
  const actions = { await_payment:'Mark awaiting payment',confirm_payment:'Verify payment and confirm order',
    start_production:'Start production' } as const
  return <><AdminSection title="Production and payment">
    <BriefFields fields={[
      ['Accepted quotation',quote?.number],['Latest design',design ? `Version ${design.version} · ${design.status.replaceAll('_',' ')}` : null],
      ['Required advance',money(quote?.advance_paise)],['Production status',order ? <Status value={order.status}/> : null],
      ['Payment reference',order?.payment_reference],['Verified payment',money(order?.verified_payment_paise)],
      ['Confirmed',dateLabel(order?.confirmed_at,true)],['Started',dateLabel(order?.started_at,true)],['Completed',dateLabel(order?.completed_at,true)],
    ]}/>
    <div className="studio-management-actions">
      {request.status==='design_approved' && <button type="button" className="admin-button" onClick={() => setConfirm('await_payment')}>{actions.await_payment}</button>}
      {commerce.isSuccess && !commerce.data?.status && ['design_approved','awaiting_payment'].includes(request.status) && <button type="button" className="admin-button primary"
        onClick={() => setConfirm('confirm_payment')}>{actions.confirm_payment}</button>}
      {request.status==='confirmed' && <button type="button" className="admin-button primary" onClick={() => setConfirm('start_production')}>{actions.start_production}</button>}
    </div>
    {confirm && <form className="studio-management-form studio-decision" key={confirm} onSubmit={event => {
      event.preventDefault()
      const fields = new FormData(event.currentTarget)
      void run(async () => {
        await studioManagement.action(request.id,confirm,confirm==='confirm_payment' ? {
          amount_paise: paise(String(fields.get('amount')??'')),payment_reference: String(fields.get('reference')??''),
        } : {})
        setConfirm(null); await refresh()
      })
    }}>
      <h3>{actions[confirm]}</h3>
      {confirm==='confirm_payment' && <>
        <p>Check the payment independently before recording the amount and reference.</p>
        <label>Verified amount (₹)<input name="amount" type="number" min={0} step=".01" required defaultValue={rupees(quote?.advance_paise)}/></label>
        <label>Payment reference<input name="reference" maxLength={160} required={Boolean(quote?.advance_paise)}/></label>
      </>}
      <div className="studio-management-actions">
        <button type="submit" className="admin-button primary" disabled={busy}>Confirm</button>
        <button type="button" className="admin-button" disabled={busy} onClick={() => setConfirm(null)}>Dismiss</button>
      </div>
    </form>}
    <ErrorText error={error}/>
  </AdminSection>
    {order && production.isLoading && <p role="status">Loading manufacturing progress…</p>}
    <ErrorText error={production.error}/>
    <ErrorText error={commerce.error}/>
    {commerce.data?.status && <OrderCommerce id={request.id} data={commerce.data} admin refresh={refresh}/>}
    {production.data?.production && <ProductionDesk order={production.data.production} admin refresh={refresh}/>}
  </>
}

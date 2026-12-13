import { useEffect, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Link } from 'react-router-dom'
import { requireSupabase } from '../../lib/supabase'
import { CompanyName, CorporateDetails, ParentLink } from './Identity'
import { informationRoutes, policies, policyDecisions, type InformationPath } from './policies'
import { businessFields, businessIdentity, businessQueryKey, identityFields, useBusiness, type BusinessIdentity } from './settings'

const tabs = ['Brand Information','Parent Company','Registered Address','Tax & Registration','Customer Support',
  'Grievance Officer','Legal Policies','Invoice Settings','Social Media','Compliance Checklist'] as const
const policyPaths = Object.keys(policies).filter(path => path !== 'legal-information') as InformationPath[]
const identityKey = 'business_identity'
const seriesKey = 'business_invoice_series'

export default function BusinessAdmin() {
  const client = useQueryClient()
  const [tab, setTab] = useState<typeof tabs[number]>('Brand Information')
  const [dirty, setDirty] = useState(false)
  const [notification, setNotification] = useState('')
  const access = useQuery({ queryKey: ['business-admin-access'], queryFn: async () => {
    const { data, error } = await requireSupabase().rpc('can_manage_business')
    if (error) throw error
    return data
  }, retry: false })
  const business = useBusiness()
  const series = useQuery({ queryKey: ['business-series'], enabled: access.data === true, queryFn: async () => {
    const { data, error } = await requireSupabase().from('website_settings').select('value,updated_at').eq('key',seriesKey).single()
    if (error) throw error
    return data
  }, retry: false })
  const history = useQuery({ queryKey: ['business-history'], enabled: access.data === true, queryFn: async () => {
    const { data, error } = await requireSupabase().from('audit_logs').select('id,record_id,action,created_at,actor_id')
      .in('record_id',[identityKey,seriesKey,...policyPaths.map(path => informationRoutes[path])])
      .order('created_at',{ ascending:false }).limit(30)
    if (error) throw error
    return data
  }, retry: false })

  useEffect(() => {
    if (!dirty) return
    const warn = (event: BeforeUnloadEvent) => { event.preventDefault(); event.returnValue = '' }
    const confirmNavigation = (event: MouseEvent) => {
      if (!(event.target instanceof Element) || event.defaultPrevented || event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return
      const link = event.target.closest<HTMLAnchorElement>('a[href]')
      if (link && !link.target && link.href !== window.location.href &&
        !window.confirm('Discard unsaved changes?')) {
        event.preventDefault(); event.stopPropagation()
      }
    }
    window.addEventListener('beforeunload', warn)
    document.addEventListener('click',confirmNavigation,true)
    return () => {
      window.removeEventListener('beforeunload', warn)
      document.removeEventListener('click',confirmNavigation,true)
    }
  }, [dirty])

  if (access.isPending) return <p role="status">Checking business settings access…</p>
  if (!access.data) return <p role="alert">Business settings require an authorised administrator with MFA.</p>
  const fields = tab in businessFields ? businessFields[tab as keyof typeof businessFields] : null
  const updated = () => { setDirty(false); setNotification('Changes saved.'); void client.invalidateQueries({ queryKey: ['business-history'] }); void client.invalidateQueries({ queryKey:['business-policy-status'] }) }
  return <>
    <header className="admin-page-header"><div><Link to="/admin/settings">Store settings</Link><h1>Business &amp; Legal Information</h1></div></header>
    <nav className="business-admin-tabs" aria-label="Business settings">
      {tabs.map(next => <button type="button" className="admin-button" key={next}
        aria-current={tab === next ? 'page' : undefined} onClick={() => {
          if (next === tab || (dirty && !window.confirm('Discard unsaved changes?'))) return
          setDirty(false); setNotification(''); setTab(next)
        }}>{next}</button>)}
    </nav>
    <section className="admin-panel">
      {notification && <p role="status">{notification}</p>}
      {fields && (business.updatedAt ? <IdentityForm key={tab+business.updatedAt} starting={business.identity}
        updatedAt={business.updatedAt} fields={fields} setDirty={setDirty} onSaved={() => {
          void client.invalidateQueries({ queryKey: businessQueryKey }); updated()
        }}/> : <p role="status">{business.query.isPending ? 'Loading settings…' : 'Business settings are unavailable.'}</p>)}
      {tab === 'Legal Policies' && <PolicyEditor setDirty={setDirty} onSaved={updated}/>}
      {tab === 'Invoice Settings' && (series.data ? <InvoiceForm key={series.data.updated_at} updatedAt={series.data.updated_at}
        initial={String(series.data.value)} setDirty={setDirty} onSaved={() => {
          void client.invalidateQueries({ queryKey: ['business-series'] }); updated()
        }}/> : <p role="status">{series.isPending ? 'Loading invoice series…' : 'Invoice series is unavailable.'}</p>)}
      {tab === 'Compliance Checklist' && <Checklist identity={business.identity} />}
    </section>
    <section className="admin-panel">
      <h2>Change history</h2>
      {history.isError && <p>Change history is unavailable for this account.</p>}
      {history.data?.length === 0 && <p>No recorded changes.</p>}
      {!!history.data?.length && <ul>{history.data.map(item => <li key={item.id}>
        {new Date(item.created_at).toLocaleString('en-IN', { timeZone:'Asia/Kolkata' })} · {item.record_id} · {item.action}
      </li>)}</ul>}
    </section>
  </>
}

type FormActions = { setDirty: (value: boolean) => void; onSaved: () => void }

function IdentityForm({ starting, updatedAt, fields, setDirty, onSaved }: FormActions & {
  starting: BusinessIdentity; updatedAt: string; fields: readonly (typeof identityFields)[number][]
}) {
  const [form, setForm] = useState(starting)
  const [preview, setPreview] = useState(false)
  const save = useMutation({ mutationFn: async () => {
    const payload = Object.fromEntries(Object.entries(form).map(([key, value]) => [
      key, ['cin','gstin'].includes(key) ? value.trim().toUpperCase() : value.trim(),
    ]))
    const { error } = await requireSupabase().rpc('save_business_setting', {
      setting_key: identityKey, payload, expected_updated_at: updatedAt,
    })
    if (error) throw error
  }, onSuccess: onSaved })

  return <form onSubmit={event => { event.preventDefault(); save.mutate() }}>
    <p>Last updated {new Date(updatedAt).toLocaleString('en-IN', { timeZone:'Asia/Kolkata' })}</p>
    <div className="business-form-grid">{fields.map(([key,label,type]) => {
      const props = { value: form[key], maxLength: 1800, onChange: (event: React.ChangeEvent<HTMLInputElement | HTMLTextAreaElement>) => {
        const next = { ...form, [key]: event.target.value }
        setForm(next); setDirty(Object.keys(next).some(field => next[field as keyof BusinessIdentity] !== starting[field as keyof BusinessIdentity]))
      } }
      return <label className="admin-field" key={key}>{label}
        {type === 'textarea' ? <textarea {...props} rows={3}/> : <input {...props} type={type}
          required={['brand_name','tagline','parent_brand','legal_name','parent_website','constitution'].includes(key)}/>}
      </label>
    })}</div>
    <div className="business-actions">
      <button type="submit" className="admin-button primary" disabled={save.isPending}>Save</button>
      <button type="button" className="admin-button" onClick={() => { setForm(starting); setDirty(false); setPreview(false); save.reset() }}>Cancel</button>
      <button type="button" className="admin-button" aria-expanded={preview} onClick={() => setPreview(!preview)}>Preview</button>
    </div>
    {save.error && <p role="alert">{save.error.message}</p>}
    {save.isSuccess && <p role="status">Business information saved.</p>}
    {preview && <div><p>{form.brand_name} · {form.tagline}</p><p>A Venture of <ParentLink identity={businessIdentity(form)} /></p>
      <p><CompanyName identity={form}/></p><CorporateDetails identity={form}/></div>}
  </form>
}

function InvoiceForm({ initial, updatedAt, setDirty, onSaved }: FormActions & { initial: string; updatedAt: string }) {
  const [prefix, setPrefix] = useState(initial)
  const [preview, setPreview] = useState(false)
  const save = useMutation({ mutationFn: async () => {
    const { error } = await requireSupabase().rpc('save_business_setting', {
      setting_key: seriesKey, payload: prefix, expected_updated_at: updatedAt,
    })
    if (error) throw error
  }, onSuccess: onSaved })
  const [indiaDate] = useState(() => new Date(Date.now() + 330 * 60_000))
  const year = indiaDate.getUTCFullYear() - Number(indiaDate.getUTCMonth() < 3)
  return <form onSubmit={event => { event.preventDefault(); save.mutate() }}>
    <label className="admin-field">Invoice series<input required pattern="[A-Z0-9]{1,5}" maxLength={5} value={prefix}
      onChange={event => { const value = event.target.value.toUpperCase(); setPrefix(value); setDirty(value !== initial) }}/></label>
    <p>Last updated {new Date(updatedAt).toLocaleString('en-IN', { timeZone:'Asia/Kolkata' })}</p>
    <div className="business-actions"><button className="admin-button primary" disabled={save.isPending}>Save</button>
      <button type="button" className="admin-button" onClick={() => { setPrefix(initial); setDirty(false); save.reset() }}>Cancel</button>
      <button type="button" className="admin-button" onClick={() => setPreview(!preview)}>Preview</button></div>
    {preview && <p>{prefix}/{String(year).slice(-2)}-{String(year+1).slice(-2)}/001</p>}
    {save.error && <p role="alert">{save.error.message}</p>}
    {save.isSuccess && <p role="status">Invoice series saved.</p>}
  </form>
}

type PolicyRecord = { title: string; excerpt: string | null; updated_at: string; body: {
  text?: string; effective_date?: string; legal_reviewed?: boolean; sections?: Array<{ title: string; copy: string }>
} }

function PolicyEditor({ setDirty, onSaved }: FormActions) {
  const [path, setPath] = useState(policyPaths[0])
  const [preview, setPreview] = useState('')
  const client = useQueryClient()
  const slug = informationRoutes[path]
  const key = ['business-policy',slug]
  const query = useQuery({ queryKey:key, queryFn: async () => {
    const { data,error } = await requireSupabase().rpc('business_policy_admin',{ page_slug:slug })
    if (error) throw error
    return data as unknown as PolicyRecord | null
  }, retry:false })
  const save = useMutation({ mutationFn: async (form: FormData) => {
    const { error } = await requireSupabase().rpc('business_policy_admin', { page_slug:slug, payload: {
      title:String(form.get('title')), excerpt:String(form.get('excerpt')), text:String(form.get('text')),
      effective_date:String(form.get('effective')), approved:form.get('approved') === 'on',
      expected_updated_at:query.data?.updated_at ?? null,
    } })
    if (error) throw error
  }, onSuccess: () => { onSaved(); void client.invalidateQueries({ queryKey:key }); void client.invalidateQueries({ queryKey:['content-page',slug] }) } })
  const record = query.data
  const draft = policies[path]!
  const [edited, setEdited] = useState(false)
  const reset = () => { setDirty(false); setEdited(false); setPreview(''); save.reset() }
  return <>
    <label className="admin-field">Policy<select value={path} onChange={event => {
      if (edited && !save.isSuccess && !window.confirm('Discard unsaved changes?')) return
      setPath(event.target.value as InformationPath); reset()
    }}>{policyPaths.map(option => <option key={option} value={option}>{policies[option]?.title}</option>)}</select></label>
    <ul>{policyDecisions.map(item => <li key={item}>{item}</li>)}</ul>
    {query.isError && <p role="alert">{query.error.message}</p>}
    {query.isSuccess && <form key={slug+(record?.updated_at ?? '')} onChange={() => {setDirty(true); setEdited(true); save.reset()}}
      onSubmit={event => { event.preventDefault(); save.mutate(new FormData(event.currentTarget)) }}>
      <div className="business-form-grid">
        <label className="admin-field">Title<input name="title" required maxLength={160} defaultValue={record?.title ?? draft.title}/></label>
        <label className="admin-field">Effective date<input name="effective" type="date" defaultValue={record?.body.effective_date ?? ''}/></label>
      </div>
      <label className="admin-field">Summary<input name="excerpt" maxLength={500} defaultValue={record?.excerpt ?? draft.intro}/></label>
      <label className="admin-field">Policy text<textarea name="text" rows={10} required maxLength={30000}
        defaultValue={record?.body.text ?? (record?.body.sections?.map(section => `${section.title}\n${section.copy}`) ??
          draft.sections.map(([title,copy]) => `${title}\n${copy}`)).join('\n\n')}/></label>
      <label><input type="checkbox" name="approved" defaultChecked={record?.body.legal_reviewed}/> Approved by legal reviewer for publication</label>
      {record && <p>Last updated {new Date(record.updated_at).toLocaleString('en-IN', { timeZone:'Asia/Kolkata' })}</p>}
      <div className="business-actions"><button className="admin-button primary" disabled={save.isPending}>Save</button>
        <button type="reset" className="admin-button" onClick={reset}>Cancel</button>
        <button type="button" className="admin-button" onClick={event =>
          setPreview(String(new FormData(event.currentTarget.form!).get('text')))}>Preview</button>
        <Link to={`/${path}`} target="_blank" rel="noopener noreferrer">Open public page</Link></div>
      {save.error && <p role="alert">{save.error.message}</p>}
      {save.isSuccess && <p role="status">Policy saved.</p>}
      {preview && <p className="business-copy">{preview}</p>}
    </form>}
  </>
}

function Checklist({ identity }: { identity: BusinessIdentity }) {
  const review = useQuery({ queryKey:['business-policy-status'], retry:false, queryFn:async () =>
    Promise.all(policyPaths.map(async path => {
      const { data,error } = await requireSupabase().rpc('business_policy_admin',{ page_slug:informationRoutes[path] })
      if (error) throw error
      return [path,(data as unknown as PolicyRecord | null)?.body.legal_reviewed === true] as const
    })),
  })
  const missing = identityFields.filter(([key,,,required]) => required && !identity[key]).map(([,label]) => label)
  return <>
    <h2>Production compliance checklist</h2>
    <h3>Completed</h3><p>Corporate disclosure layout, legal policy routes and a complaint record with a downloadable copy.</p>
    <h3>Missing information</h3>
    {missing.length ? <><p role="alert">Complete or confirm these items before production launch.</p><ul>{missing.map(label => <li key={label}>{label}</li>)}</ul></>
      : <p>All tracked identity fields are populated. Verify their accuracy and official registration details.</p>}
    <h3>Requires administrator action</h3><ul>
      <li>Confirm branch, fax and registration applicability, and maintain verified contacts and addresses.</li>
      <li>Monitor grievance deadlines, contact complainants, record communications and arrange National Consumer Helpline convergence.</li>
      <li>Confirm listing data, sponsored placement disclosures, price history and imported goods information where applicable.</li>
    </ul>
    <h3>Policy review</h3>
    {review.isError && <p role="alert">Could not check policy approvals.</p>}
    {review.isPending && <p role="status">Checking policy approvals…</p>}
    {review.data && <ul>{review.data.map(([path,approved]) =>
      <li key={path}>{policies[path]?.title} · {approved ? 'Approved for publication' : 'Requires legal review'}</li>)}</ul>}
    <h3>Requires legal or CA verification</h3><ul>
      <li>Approve the legal drafts and confirm the company disclosure and privacy obligations, including the DPDP enforcement timeline.</li>
      <li>Verify invoice issuance, taxes, seller classification, GSTIN and required credit, refund and receipt documentation.</li>
      <li>Review the 2027 e-commerce amendments, marketplace rules, Legal Metrology and annual dark-pattern self-audit.</li>
    </ul>
  </>
}

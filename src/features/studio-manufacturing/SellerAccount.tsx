import { newRequestId } from '../../lib/requestId'
import { useRef, useState } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useAuth } from '../../context/AuthContext'
import { usePageMeta } from '../../hooks/usePageMeta'
import { AdminSection, ErrorText, Status } from '../studio-management/shared'
import { isStudioId } from '../custom-studio/draft'
import { vendorDateInput } from '../../pages/admin/vendors/format'
import { ProfileChangeFields } from '../../pages/admin/vendors/VendorProfileChanges'
import { VendorPager, VendorTable } from '../../pages/admin/vendors/shared'
import { profileFields, vendorWorkspace, vendorWorkspaceKey, type Preferences, type ProfileValues } from '../../services/vendorWorkspace'
import { manufacturing, manufacturingKey, sellerStudioPath } from './api'
import { SellerInbox } from './SellerInbox'
import './manufacturing.css'

const sections = [['profile','Profile changes'],['preferences','Notification settings'],['inbox','Vendor inbox'],['reports','Reports'],['reviews','Published ratings']] as const
const fields = Object.keys(profileFields) as (keyof typeof profileFields)[]

export default function SellerAccount() {
  const {user} = useAuth()
  const [params,setParams] = useSearchParams()
  const selected = params.get('vendor')
  const tab = sections.find(([key])=>key===params.get('tab'))?.[0] ?? 'profile'
  const accounts = useQuery({queryKey:[...manufacturingKey,'vendor-accounts',user?.id],queryFn:manufacturing.accounts,enabled:Boolean(user),retry:false})
  const vendor = selected ? accounts.data?.find(item=>item.id===selected) : accounts.data?.[0]
  usePageMeta('Vendor account','Review your Factory1800 Vendor profile, inbox and reports.',{noindex:true})
  return <main className="shell studio-seller">
    <header className="studio-seller-header">
      <div><h1>Vendor account</h1><Link to={`${sellerStudioPath}${vendor ? `?vendor=${vendor.id}` : ''}`}>Custom Orders</Link></div>
      {Boolean(accounts.data?.length) && <label>Vendor account<select value={vendor?.id ?? ''}
        onChange={event=>setParams({tab,vendor:event.target.value})}>
        {!vendor&&<option value="">Choose a Vendor</option>}
        {accounts.data?.map(account=><option key={account.id} value={account.id}>{account.name}</option>)}
      </select></label>}
    </header>
    <ErrorText error={accounts.error}/>
    {accounts.isSuccess&&!vendor&&<p role="alert">An approved Vendor account is required for this workspace.</p>}
    {vendor&&<>
      <nav className="studio-seller-nav" aria-label="Vendor account sections">{sections.map(([key,label])=>
        <Link key={key} to={`?vendor=${vendor.id}&tab=${key}`} aria-current={tab===key?'page':undefined}>{label}</Link>)}</nav>
      {tab==='profile'&&<SellerProfile key={`${vendor.id}:${params.get('change') ?? ''}`} vendor={vendor.id} change={params.get('change')}/>}
      {tab==='preferences'&&<SellerPreferences key={vendor.id} vendor={vendor.id}/>}
      {tab==='inbox'&&<SellerInbox key={vendor.id} vendor={vendor.id}/>}
      {tab==='reports'&&<SellerReport key={vendor.id} vendor={vendor.id}/>}
      {tab==='reviews'&&<SellerReviews key={vendor.id} vendor={vendor.id}/>}
    </>}
  </main>
}

function SellerProfile({vendor,change}:{vendor:string;change:string|null}) {
  const {user} = useAuth()
  const [page,setPage] = useState(1)
  const retry = useRef<{key:string; id:string} | null>(null)
  const client = useQueryClient()
  const prefix = [...vendorWorkspaceKey,'profile','vendor',user?.id,vendor]
  const valid = !change || isStudioId(change)
  const query = useQuery({queryKey:[...prefix,page,change],queryFn:()=>vendorWorkspace.profile(vendor,'vendor',page,change ?? undefined),
    enabled:valid,retry:false})
  const submit = useMutation({
    mutationFn:(patch:ProfileValues)=>{
      const key = JSON.stringify(patch)
      if (key !== retry.current?.key) retry.current={key,id:newRequestId()}
      return vendorWorkspace.submitProfile(vendor,retry.current.id,patch)
    },
    onSuccess:()=>client.invalidateQueries({queryKey:prefix}),
  })
  return <AdminSection title="Profile changes">
    {!valid && <p role="alert">Profile change unavailable.</p>}
    <ErrorText error={query.error??submit.error}/>
    {query.data && <>
      {query.data.can_submit&&!change&&<form className="studio-management-form" onSubmit={event=>{
        event.preventDefault()
        const values = new FormData(event.currentTarget)
        const patch: ProfileValues = {}
        for (const field of fields) {
          const next = String(values.get(field) ?? '').trim() || null
          if (next !== (query.data.profile[field] ?? null)) patch[field] = next
        }
        submit.mutate(patch)
      }}>
        <p>Factory1800 reviews requests before changing the approved profile.</p>
        {fields.map(field=><label key={field}>{profileFields[field]}
          {field==='business_description' ? <textarea name={field} maxLength={2000} defaultValue={query.data.profile[field]??''}/> :
            <input name={field} type={field==='business_email'?'email':field==='website_url'?'url':'text'} required={field==='store_name'}
              maxLength={field==='store_name'?120:field==='business_phone'?32:field==='business_email'?254:500}
              defaultValue={query.data.profile[field]??''}/>}
        </label>)}
        <button className="admin-button primary" disabled={submit.isPending}>Submit changes for review</button>
      </form>}
      {submit.isSuccess&&<p role="status">Change request recorded.</p>}
      {query.data.rows.map(row=><section className="admin-panel admin-vendor-panel" key={row.id}>
        <header><h3>{new Date(row.created_at).toLocaleDateString('en-IN')}</h3><Status value={row.state}/></header>
        <ProfileChangeFields change={row}/>{row.review_note&&<p>{row.review_note}</p>}
      </section>)}
      {!query.data.rows.length && <p>{change ? 'Profile change unavailable.' : 'No profile change requests.'}</p>}
      {!change&&<VendorPager page={page} total={query.data.count} change={setPage}/>}
    </>}
  </AdminSection>
}

function SellerPreferences({vendor}:{vendor:string}) {
  const {user} = useAuth()
  const client = useQueryClient()
  const key = [...vendorWorkspaceKey,'preferences',user?.id,vendor]
  const query = useQuery({queryKey:key,queryFn:()=>vendorWorkspace.preferences(vendor),retry:false})
  const save = useMutation({
    mutationFn:(patch:Pick<Preferences,'low_stock'|'reminders'>)=>vendorWorkspace.preferences(vendor,patch),
    onSuccess:settings=>client.setQueryData(key,settings),
  })
  return <AdminSection title="Notification settings">
    <ErrorText error={query.error??save.error}/>
    {query.data&&<form key={JSON.stringify(query.data)} onSubmit={event=>{
      event.preventDefault()
      const form = new FormData(event.currentTarget)
      save.mutate({low_stock:form.has('low_stock'),reminders:form.has('reminders')})
    }}>
      <fieldset className="studio-reset-fieldset" disabled={!query.data.can_edit||save.isPending}>
        <label className="studio-manage-check"><input name="low_stock" type="checkbox" defaultChecked={query.data.low_stock}/> Submission low-stock alerts</label>
        <label className="studio-manage-check"><input name="reminders" type="checkbox" defaultChecked={query.data.reminders}/> Optional fulfilment reminders</label>
        {query.data.can_edit&&<button className="admin-button primary">Save notification settings</button>}
      </fieldset>
      <p>Required operational and security notices stay enabled.</p>
      {save.isSuccess&&<p role="status">Notification settings saved.</p>}
    </form>}
  </AdminSection>
}

function MetricTable({entries}: {entries: [string,number|string][]}) {
  return <dl>{entries.map(([label,value])=><div key={label}><dt>{label}</dt><dd>{value}</dd></div>)}</dl>
}

function inr(value:string|number) {
  const paise = BigInt(value)
  const absolute = paise < 0n ? -paise : paise
  return `${paise < 0n ? '−' : ''}₹${(absolute/100n).toLocaleString('en-IN')}.${String(absolute%100n).padStart(2,'0')}`
}

function SellerReport({vendor}:{vendor:string}) {
  const {user} = useAuth()
  const [page,setPage] = useState(1)
  const [dates,setDates] = useState(()=>({start:vendorDateInput(new Date(Date.now()-29*86400000)),end:vendorDateInput(new Date())}))
  const query = useQuery({queryKey:[...vendorWorkspaceKey,'performance',user?.id,vendor,dates,page],
    queryFn:()=>vendorWorkspace.performance(vendor,dates.start,dates.end,page),retry:false})
  const data = query.data
  return <AdminSection title="Vendor performance">
    <form className="admin-vendor-actions" onSubmit={event=>{
      event.preventDefault()
      const values = new FormData(event.currentTarget)
      setDates({start:String(values.get('start')),end:String(values.get('end'))})
      setPage(1)
    }}>
      <label>From <input name="start" type="date" required defaultValue={dates.start}/></label>
      <label>To <input name="end" type="date" required defaultValue={dates.end}/></label>
      <button className="admin-button">Apply dates</button>
    </form>
    {query.isPending&&<p role="status">Loading report…</p>}
    <ErrorText error={query.error}/>
    {data&&<>
      <h3>Selected period</h3>
      <MetricTable entries={[
        ['Fulfilments created',data.period.fulfilments_created],['Deliveries completed',data.period.deliveries_completed],
        ['Return cases opened',data.period.returns_opened],['Posted catalogue earnings',inr(data.posted_earning_paise)],
        ['Invoices awaiting review',data.invoices.awaiting],['Approved supplier invoice amount',inr(data.invoices.approved_paise)],
      ]}/>
      <h3>Current inventory and settlement balances</h3>
      <MetricTable entries={[
        ['Vendor-submitted units in stock',data.submission_stock.units],
        ['Low-stock submissions',data.submission_stock.low_stock_products],['Out-of-stock submissions',data.submission_stock.out_of_stock_products],
        ['Pending or failed payments',inr(data.settlements.awaiting_paise)],['Processing',inr(data.settlements.processing_paise)],
        ['Confirmed payments',inr(data.settlements.confirmed_paise)],['Outstanding',inr(data.settlements.outstanding_paise)],
      ]}/>
      <h3>Assignment performance for fulfilments created in the selected period</h3>
      {data.assignments.length ? <VendorTable columns={['Product snapshot','Assignment','Fulfilments','Units ordered','Units delivered','Units cancelled']}>
        {data.assignments.map(row=><tr key={`${row.assignment_id}:${row.product_name}`}><td>{row.product_name}</td><td>{row.assignment_id??'—'}</td>
          <td>{row.fulfilments}</td><td>{row.ordered_units}</td><td>{row.delivered_units}</td><td>{row.cancelled_units}</td></tr>)}
      </VendorTable> : <p>No catalogue assignments in this period.</p>}
      <VendorPager page={page} total={data.assignment_count} change={setPage}/>
    </>}
  </AdminSection>
}

function SellerReviews({vendor}:{vendor:string}) {
  const {user} = useAuth()
  const [page,setPage] = useState(1)
  const query = useQuery({queryKey:[...vendorWorkspaceKey,'ratings',user?.id,vendor,page],queryFn:()=>vendorWorkspace.ratings(vendor,page),retry:false})
  return <AdminSection title="Published product ratings">
    <ErrorText error={query.error}/>
    {query.data && <>
      {query.data.count ? <VendorTable columns={['Assigned product','Average rating','Published ratings','5 stars','4 stars','3 stars','2 stars','1 star']}>
        {query.data.rows.map(row=><tr key={row.product_id}><td>{row.product_name}</td><td>{row.average_rating}</td><td>{row.review_count}</td>
          {[5,4,3,2,1].map(rating=><td key={rating}>{row.ratings[rating]}</td>)}</tr>)}
      </VendorTable> : <p>No published ratings for your assigned products.</p>}
      <VendorPager page={page} total={query.data.count} change={setPage}/>
    </>}
  </AdminSection>
}

import { useState, type FormEvent } from 'react'
import { Link, NavLink, useParams, useSearchParams } from 'react-router-dom'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { SellerInbox } from './SellerInbox'
import { isStudioId } from '../custom-studio/draft'
import { useAuth } from '../../context/AuthContext'
import { usePageMeta } from '../../hooks/usePageMeta'
import { AdminSection, ErrorText, Status } from '../studio-management/shared'
import { dateLabel, money, paise, rupees } from '../studio-management/format'
import { useTask } from '../studio-management/useTask'
import { Evidence } from './Evidence'
import { ProductionDesk, SettlementCard } from './ProductionDesk'
import { manufacturing, manufacturingKey, sellerStudioPath, type Assignment, type Portal, type VendorAccount } from './api'
import { parseList, readField, today } from './format'
import './manufacturing.css'

const sections = [
  ['overview','Overview'],['new','New Assignments'],['quotations','Quotation Requests'],['accepted','Accepted Assignments'],
  ['production','Production Orders'],['quality','Quality Inspection'],['completed','Completed Orders'],
  ['earnings','Earnings'],['settlements','Settlements'],['capabilities','Capabilities'],['inbox','Studio inbox'],
] as const
type Section = typeof sections[number][0]
function sellerLink(section:string,vendor:string) {
  return `${sellerStudioPath}/${section}?vendor=${encodeURIComponent(vendor)}`
}
function matches(section:Section,assignment:Assignment) {
  switch (section) {
    case 'new': return assignment.status==='invited'
    case 'quotations': return ['accepted','quoted','declined','not_selected','withdrawn'].includes(assignment.status)
    case 'accepted': return assignment.status==='selected'
    case 'production': return assignment.production?.status==='in_production'
    case 'quality': return assignment.production?.stage==='quality_inspection'||Boolean(assignment.production?.inspections.length)
    case 'completed': return assignment.production?.status==='completed'
    case 'earnings': case 'settlements': return Boolean(assignment.production?.settlement)
    default: return true
  }
}

export default function SellerStudio() {
  const {user}=useAuth()
  const { section, assignment }=useParams()
  const [search,setSearch]=useSearchParams()
  const selected=search.get('vendor')
  const request=search.get('request')
  const active=sections.find(([key])=>key===section)?.[0]??'overview'
  const client=useQueryClient()
  usePageMeta('Vendor Custom Orders','Manage Factory1800 Custom Studio assignments and production.',{noindex:true})
  const accounts=useQuery({queryKey:[...manufacturingKey,'vendor-accounts',user?.id],queryFn:manufacturing.accounts,enabled:Boolean(user),retry:false})
  const vendor=selected ? accounts.data?.find(item=>item.id===selected) : accounts.data?.[0]
  const portal=useQuery({queryKey:[...manufacturingKey,'portal',user?.id,vendor?.id],queryFn:()=>manufacturing.portal(vendor!.id),
    enabled:Boolean(vendor),retry:false})
  const refresh=()=>client.invalidateQueries({queryKey:manufacturingKey})
  const requestAssignments = isStudioId(request) ? portal.data?.assignments.filter(item=>item.request_id===request) ?? [] : []
  const open = new Set(['invited','accepted','quoted','selected'])
  const chosen = assignment
    ? portal.data?.assignments.find(item=>item.id===assignment && (!request || item.request_id===request))
    : requestAssignments.find(item=>open.has(item.status)) ?? requestAssignments[0]
  const focused = Boolean(assignment || request)
  const rows=portal.data?.assignments.filter(item=>matches(active,item))??[]
  return <main className="shell studio-seller">
    <header className="studio-seller-header"><div><p>Factory1800 Seller Central</p><h1>Custom Orders</h1></div>
      {Boolean(accounts.data?.length)&&<label>Vendor account<select value={vendor?.id ?? ''} onChange={event=>setSearch({vendor:event.target.value})}>
        {!vendor && <option value="">Choose an approved Vendor</option>}
        {accounts.data?.map(item=><option value={item.id} key={item.id}>{item.name}</option>)}
      </select></label>}<Link to={`/seller/account${vendor ? `?vendor=${vendor.id}` : ''}`}>Vendor account and reports</Link></header>
    <ErrorText error={accounts.error??portal.error}/>
    {accounts.isLoading&&<p role="status">Checking existing vendor memberships…</p>}
    {accounts.isSuccess&&!accounts.data.length&&<section className="admin-panel studio-management-empty">
      <h2>Approved vendor membership required</h2><p>Sign in with the Auth account linked to an approved Factory1800 vendor.</p>
      <Link className="text-link" to="/account">My account</Link>
    </section>}
    {selected && accounts.isSuccess && !vendor && <p role="alert">This account is unavailable.</p>}
    {vendor&&<>
      <nav className="studio-seller-nav" aria-label="Vendor custom orders">{sections.map(([key,label])=>
        <NavLink key={key} to={sellerLink(key,vendor.id)} end={false} className={active===key&&!focused?'active':undefined}>{label}</NavLink>)}</nav>
      {portal.isLoading&&<p role="status">Loading vendor custom orders…</p>}
      {portal.data&&<>
        {focused&&!chosen&&<p role="alert">This Studio record is unavailable for the selected account.</p>}
        {requestAssignments.length>1&&<nav className="studio-seller-nav" aria-label="Assignments for this request">
          {requestAssignments.map((item,index)=><Link key={item.id}
            to={`${sellerStudioPath}/overview/${item.id}?vendor=${vendor.id}&request=${item.request_id}`}
            aria-current={chosen?.id===item.id?'page':undefined}>Assignment {index+1} · {item.status.replaceAll('_',' ')}</Link>)}
        </nav>}
        {chosen&&<AssignmentDetail key={chosen.id} assignment={chosen} vendor={vendor} refresh={refresh}/>}
        {!focused&&active==='capabilities'&&<CapabilityForm key={vendor.id} vendor={vendor} data={portal.data} refresh={refresh}/>}
        {!focused&&active==='overview'&&<SellerOverview data={portal.data} vendor={vendor.id}/>}
        {!focused&&active==='inbox'&&<SellerInbox key={vendor.id} vendor={vendor.id} studio/>}
        {!focused&&active!=='capabilities'&&active!=='overview'&&active!=='inbox'&&
          <AssignmentList rows={rows} vendor={vendor.id} section={active}/>}
      </>}
    </>}
  </main>
}

function SellerOverview({data,vendor}:{data:Portal;vendor:string}) {
  const stats:[Section,string,number][]=[
    ['new','New assignments',data.assignments.filter(item=>matches('new',item)).length],
    ['quotations','Quotation requests',data.assignments.filter(item=>['accepted','quoted'].includes(item.status)).length],
    ['production','In production',data.assignments.filter(item=>matches('production',item)).length],
    ['completed','Completed',data.assignments.filter(item=>matches('completed',item)).length],
  ]
  return <>
    <AdminSection title="Manufacturing eligibility">
      <Status value={data.capabilities?.approval_status??'profile_required'}/>
      {data.capabilities?.review_note&&<p>{data.capabilities.review_note}</p>}
      <p><Link className="text-link" to={sellerLink('capabilities',vendor)}>Manage manufacturing capabilities</Link></p>
    </AdminSection>
    <div className="studio-metric-grid">{stats.map(([key,label,count])=><Link key={key} to={sellerLink(key,vendor)} className="admin-panel studio-metric">
      <span>{label}</span><strong>{count}</strong></Link>)}</div>
    <AssignmentList rows={data.assignments.slice(0,8)} vendor={vendor} section="overview"/>
  </>
}

function CapabilityForm({vendor,data,refresh}:{vendor:VendorAccount;data:Portal;refresh:()=>Promise<unknown>}) {
  const current=data.capabilities
  const [notice,setNotice]=useState('')
  const {busy,error,run}=useTask()
  const edit=vendor.role==='owner'
  function submit(event:FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const fields=new FormData(event.currentTarget)
    void run(async()=>{
      await manufacturing.capability(vendor.id,{
        profile:readField(fields,'profile'),categories:fields.getAll('category').map(String),
        capabilities:parseList(readField(fields,'capabilities')),materials:parseList(readField(fields,'materials')),
        services:parseList(readField(fields,'services')),minimum_quantity:Number(readField(fields,'minimum')),
        production_days:Number(readField(fields,'days')),monthly_capacity:Number(readField(fields,'capacity')),
        available:fields.has('available'),supports_fulfilment:fields.has('fulfilment'),
      })
      await refresh();setNotice('Capability profile submitted for administrator review.')
    })
  }
  return <AdminSection title="Manufacturing capabilities">
    <p><Status value={current?.approval_status??'profile_required'}/></p>
    {current?.review_note&&<p>{current.review_note}</p>}
    {!edit&&<p>The vendor account owner manages this profile.</p>}
    <form className="studio-management-form" key={current?.approval_status??'new'} onSubmit={submit}>
      <fieldset className="studio-reset-fieldset" disabled={busy||!edit}>
        <label>Business profile<textarea name="profile" required maxLength={2500} defaultValue={current?.business_profile}/></label>
        <label>Manufacturing capabilities, one per line<textarea name="capabilities" required maxLength={4000}
          defaultValue={current?.capabilities.join('\n')}/></label>
        <label>Available materials, one per line<textarea name="materials" maxLength={4000} defaultValue={current?.materials.join('\n')}/></label>
        <label>Customisation services, one per line<textarea name="services" maxLength={4000} defaultValue={current?.services.join('\n')}/></label>
        <fieldset className="studio-builder-field"><legend>Supported product categories</legend><div className="studio-category-checks">
          {data.categories.map(category=><label className="studio-manage-check" key={category.id}>
            <input type="checkbox" name="category" value={category.id} defaultChecked={current?.categories.includes(category.id)}/>{category.label}
          </label>)}</div></fieldset>
        <div className="studio-management-fields">
          <label>Minimum order quantity<input name="minimum" type="number" min={1} max={100000} required defaultValue={current?.minimum_quantity??1}/></label>
          <label>Estimated production days<input name="days" type="number" min={1} max={730} required defaultValue={current?.production_days??7}/></label>
          <label>Monthly production capacity<input name="capacity" type="number" min={1} max={1000000} required defaultValue={current?.monthly_capacity??10}/></label>
        </div>
        <label className="studio-manage-check"><input name="available" type="checkbox" defaultChecked={current?.available??true}/> Available for assignments</label>
        <label className="studio-manage-check"><input name="fulfilment" type="checkbox" defaultChecked={current?.supports_fulfilment}/>
          Can fulfil Studio orders directly</label>
        {edit&&<button type="submit" className="admin-button primary">Save for review</button>}
      </fieldset>
    </form>
    {notice&&<p role="status">{notice}</p>}<ErrorText error={error}/>
    <h3>Portfolio images</h3>
    {!current&&<p>Save the profile before uploading portfolio images.</p>}
    <Evidence files={current?.files??[]} refresh={refresh} owner={current&&edit?{kind:'portfolio',id:vendor.id}:undefined}/>
  </AdminSection>
}

function AssignmentList({rows,vendor,section}:{rows:Assignment[];vendor:string;section:Section}) {
  const balances=rows.flatMap(item=>item.production?.settlement?[item.production.settlement]:[])
  const showMoney=section==='earnings'||section==='settlements'
  return <AdminSection title={section==='overview'?'Recent assignments':sections.find(([key])=>key===section)?.[1]??'Assignments'}>
    {showMoney&&<dl className="studio-brief-fields">{([
      ['Payable',balances.reduce((sum,item)=>sum+item.payable_paise,0)],
      ['Paid',balances.reduce((sum,item)=>sum+item.paid_paise,0)],
      ['Outstanding',balances.reduce((sum,item)=>sum+item.outstanding_paise,0)],
    ] as const).map(([label,value])=><div key={label}><dt>{label}</dt><dd>{money(value)}</dd></div>)}</dl>}
    {!rows.length&&<p>No matching assignments.</p>}
    {rows.length>0&&<ul className="studio-seller-assignments">{rows.map(item=><li key={item.id}>
      <div><Link className="text-link" to={sellerLink(`${section}/${item.id}`,vendor)}>{item.request.reference}</Link>
        <strong>{item.request.product_name}</strong><span>{item.request.category} · {item.request.quantity} units</span></div>
      <Status value={showMoney?item.production?.settlement?.status??item.status:item.production?.stage??item.status}/>
    </li>)}</ul>}
    {section==='settlements'&&rows.map(item=>item.production?.settlement&&<SettlementCard key={item.id}
      settlement={item.production.settlement} status={item.production.status}/>)}
  </AdminSection>
}

function AssignedMeasurements({measurement}:{measurement:NonNullable<Assignment['measurements']>}) {
  return <dl className="studio-brief-fields">
    <div><dt>Sizing</dt><dd>{measurement.standard_size??measurement.sizing_method}</dd></div>
    {Object.entries(measurement.values??{}).map(([field,value])=><div key={field}><dt>{field}</dt>
      <dd>{String(value)} {measurement.unit}</dd></div>)}
  </dl>
}

function AssignmentDetail({assignment:a,vendor,refresh}:{assignment:Assignment;vendor:VendorAccount;refresh:()=>Promise<unknown>}) {
  const {busy,error,run}=useTask()
  const open=['invited','accepted','quoted'].includes(a.status)&&a.quote_deadline>=today()&&!a.request.closed
  const [mode,setMode]=useState<'decline'|'question'|'quote'|null>(null)
  const [quoteError,setQuoteError]=useState<unknown>()
  const latest=a.quotes[0]
  async function update(operation:string,payload:Record<string,string|number>={}) {
    await manufacturing.assignment(a.request_id,operation,{...payload,assignment_id:a.id})
    setMode(null);await refresh()
  }
  return <>
    <AdminSection title={`${a.request.reference} · ${a.request.product_name}`}>
      <Link className="text-link" to={sellerLink('overview',vendor.id)}>All custom orders</Link>
      <p><Status value={a.status}/> · {a.request.category} · {a.request.quantity} units</p>
      <dl className="studio-brief-fields">
        <div><dt>Quotation deadline</dt><dd>{dateLabel(a.quote_deadline)}</dd></div>
        <div><dt>Required delivery</dt><dd>{dateLabel(a.request.required_delivery)}</dd></div>
        {a.request.subcategory&&<div><dt>Subcategory</dt><dd>{a.request.subcategory}</dd></div>}
      </dl>
      <h3>Manufacturing instructions</h3><p className="studio-preserve-lines">{a.instructions}</p>
      {a.information_request&&<p>Awaiting clarification · {a.information_request}</p>}
      {a.vendor_response&&<p>{a.vendor_response}</p>}
      {a.measurements&&<><h3>Shared sizing</h3><AssignedMeasurements measurement={a.measurements}/></>}
      {a.files.length>0&&<><h3>Authorised reference files</h3><Evidence files={a.files}/></>}
      {open&&<div className="studio-management-actions">
        {a.status==='invited'&&<button type="button" className="admin-button primary" disabled={busy} onClick={()=>void run(()=>update('accept'))}>Accept quotation request</button>}
        {a.status!=='invited'&&<button type="button" className="admin-button primary" onClick={()=>setMode('quote')}>{latest?'Submit revised vendor quote':'Submit vendor quote'}</button>}
        <button type="button" className="admin-button" onClick={()=>setMode('question')}>Request more information</button>
        <button type="button" className="admin-button" onClick={()=>setMode('decline')}>Decline invitation</button>
      </div>}
      {mode&&<form key={mode} className="studio-management-form studio-decision" onSubmit={event=>{
        event.preventDefault();setQuoteError(undefined)
        const form=new FormData(event.currentTarget)
        try {
          const note=readField(form,'note')
          const payload:Record<string,string|number>=mode==='quote'?{
            manufacturing_paise:paise(readField(form,'manufacturing')),material_paise:paise(readField(form,'material')||'0'),
            customisation_paise:paise(readField(form,'customisation')||'0'),production_days:Number(readField(form,'days')),
            minimum_quantity:Number(readField(form,'minimum')),valid_until:readField(form,'valid'),note,
          }:{note}
          void run(()=>update(mode,payload))
        } catch(reason){setQuoteError(reason)}
      }}>
        {mode==='quote'&&<div className="studio-management-fields">
          <label>Manufacturing cost (₹)<input name="manufacturing" type="number" step=".01" min={0} required defaultValue={rupees(latest?.items.manufacturing)}/></label>
          <label>Material cost (₹)<input name="material" type="number" step=".01" min={0} defaultValue={rupees(latest?.items.material)}/></label>
          <label>Customisation cost (₹)<input name="customisation" type="number" step=".01" min={0} defaultValue={rupees(latest?.items.customisation)}/></label>
          <label>Production days<input name="days" type="number" min={1} max={730} required defaultValue={latest?.production_days}/></label>
          <label>Minimum quantity<input name="minimum" type="number" min={1} max={a.request.quantity} required defaultValue={latest?.minimum_quantity??1}/></label>
          <label>Quotation valid until<input name="valid" type="date" min={today()} required defaultValue={latest?.valid_until}/></label>
        </div>}
        <label>{mode==='quote'?'Manufacturing terms':mode==='question'?'Information needed':'Decline reason (optional)'}
          <textarea name="note" maxLength={mode==='quote'?4000:2000} required={mode!=='decline'} defaultValue={mode==='quote'?latest?.terms:''}/></label>
        <div className="studio-management-actions"><button type="submit" className="admin-button primary" disabled={busy}>
          {mode==='quote'?'Send vendor quotation':mode==='question'?'Send clarification request':'Confirm decline'}</button>
          <button type="button" className="admin-button" onClick={()=>setMode(null)}>Cancel</button></div>
      </form>}
      <ErrorText error={error??quoteError}/>
    </AdminSection>
    {a.quotes.length>0&&<AdminSection title="Your quotation history"><ul className="studio-management-history">{a.quotes.map(quote=>
      <li key={quote.id}><strong>Version {quote.version} · {money(quote.total_paise)}</strong>
        <p>Manufacturing {money(quote.items.manufacturing)} · Materials {money(quote.items.material)} · Customisation {money(quote.items.customisation)}</p>
        <p>{quote.production_days} production days · Valid through {dateLabel(quote.valid_until)} · {quote.terms}</p></li>)}</ul></AdminSection>}
    {a.production&&<ProductionDesk order={a.production} admin={false} refresh={refresh}/>}
  </>
}

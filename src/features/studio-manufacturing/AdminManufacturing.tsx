import { useState, type FormEvent } from 'react'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import type { Json } from '../../types/database.types'
import type { StudioRequestDetail } from '../custom-studio/api'
import { AdminHeader, AdminSection, ErrorText, Status } from '../studio-management/shared'
import { dateLabel, money } from '../studio-management/format'
import { useTask } from '../studio-management/useTask'
import { type CategoryChoice, manufacturing, manufacturingKey, requiredStages, stages, type Assignment, type VendorChoice } from './api'
import { Evidence } from './Evidence'
import { readField, today } from './format'
import './manufacturing.css'

export function RequestManufacturing({request,refresh,configuredPrice}: {request:StudioRequestDetail;refresh:()=>Promise<unknown>;configuredPrice:boolean}) {
  const data=useQuery({queryKey:[...manufacturingKey,'admin',request.id],queryFn:()=>manufacturing.admin(request.id),retry:false})
  const client=useQueryClient()
  const {busy,error,run}=useTask()
  const [mode,setMode]=useState<'invite'|'internal'|null>(null)
  const [query,setQuery]=useState('')
  const [selected,setSelected]=useState<string[]>([])
  const state=data.data
  const assignments=state?.assignments??[]
  const editable=!['cancelled','rejected','in_production','completed','closed'].includes(request.status)
  const partner=assignments.find(assignment=>assignment.status==='selected')
  const available=(state?.vendors??[]).filter(vendor=>!assignments.some(assignment=>assignment.vendor_id===vendor.id&&
    ['invited','accepted','quoted','selected'].includes(assignment.status)))
  const filtered=available.filter(vendor=>[vendor.name,...vendor.capabilities.capabilities,...vendor.capabilities.materials,...vendor.capabilities.services]
    .join(' ').toLowerCase().includes(query.trim().toLowerCase()))
  const references=(request.customisation_attachments??[]).filter(file=>!file.cleanup_pending)
  async function action(operation:string,payload:Json={}) {
    await manufacturing.assignment(request.id,operation,payload)
    await Promise.all([client.invalidateQueries({queryKey:manufacturingKey}),refresh()])
  }
  function invite(event:FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const form=new FormData(event.currentTarget)
    void run(async()=>{
      await action('assign_many',{vendor_ids:selected,deadline:readField(form,'deadline'),note:readField(form,'instructions'),
        share_measurements:form.has('measurements'),references:form.getAll('references').map(String)})
      setSelected([]);setMode(null)
    })
  }
  return <>
    <AdminSection title="Manufacturing plan">
      {data.isLoading&&<p role="status">Loading eligible manufacturers…</p>}
      {state&&<><p><strong>{state.mode==='vendor'?'Outsourced production':'Factory1800 internal production'}</strong>
        {partner&&<> · {partner.vendor_name}</>}</p>
        {editable&&<div className="studio-management-actions">
          {!partner&&<button type="button" className="admin-button primary" onClick={()=>setMode('invite')}>{configuredPrice?'Invite eligible vendor':'Request vendor quotations'}</button>}
          {state.mode==='vendor'&&<button type="button" className="admin-button" onClick={()=>setMode('internal')}>Use internal production</button>}
        </div>}</>}
      {mode==='internal'&&<div className="studio-decision">
        <p>Choosing internal production withdraws active vendor assignments for this request.</p>
        <button type="button" className="admin-button primary" disabled={busy} onClick={()=>void run(async()=>{await action('choose_internal');setMode(null)})}>Confirm internal production</button>
        <button type="button" className="admin-button" onClick={()=>setMode(null)}>Cancel</button>
      </div>}
      {mode==='invite'&&<form className="studio-management-form studio-decision" onSubmit={invite}>
        <label>Find vendors by name, capability or material<input value={query} onChange={event=>setQuery(event.target.value)}/></label>
        {!filtered.length&&<p>No unassigned approved vendors match this category, quantity and search.</p>}
        {filtered.length>0&&<fieldset className="studio-builder-field"><legend>Eligible manufacturers</legend><div className="studio-vendor-checks">
          {filtered.map(vendor=><label key={vendor.id}>
            <input type="checkbox" checked={selected.includes(vendor.id)}
              onChange={event=>setSelected(list=>event.target.checked?[...list,vendor.id]:list.filter(id=>id!==vendor.id))}/>
            <span><strong>{vendor.name}</strong><br/>{vendor.capabilities.capabilities.join(', ')}
              {vendor.capabilities.materials.length>0&&<> · {vendor.capabilities.materials.join(', ')}</>}
              <br/>Minimum {vendor.capabilities.minimum_quantity} · Capacity {vendor.capabilities.monthly_capacity}/month</span>
          </label>)}</div></fieldset>}
        <label>{configuredPrice?'Response deadline':'Quotation deadline'}<input name="deadline" type="date" min={today()} required/></label>
        <label>Manufacturing instructions<textarea name="instructions" required maxLength={5000} placeholder="Share requirements relevant to the manufacturer."/></label>
        <label className="studio-manage-check"><input type="checkbox" name="measurements"/> Share structured sizing and measurements</label>
        {references.length>0&&<fieldset className="studio-builder-field"><legend>Authorise specific customer references</legend>
          {references.map(file=><label className="studio-manage-check" key={file.id}><input type="checkbox" name="references" value={file.id}/>{file.filename}</label>)}
        </fieldset>}
        <div className="studio-management-actions"><button type="submit" className="admin-button primary" disabled={busy||!selected.length}>
          Invite {selected.length||''} {selected.length===1?'vendor':'vendors'}</button>
          <button type="button" className="admin-button" onClick={()=>setMode(null)}>Cancel</button></div>
      </form>}
      <ErrorText error={data.error??error}/>
    </AdminSection>
    {assignments.length>0&&<Comparison assignments={assignments} editable={editable} selected={Boolean(partner)} action={action}
      agreed={configuredPrice?async(assignment,price,days,reference)=>{
        await manufacturing.selectAgreedSupplier(request.id,assignment,price,days,reference)
        await Promise.all([client.invalidateQueries({queryKey:manufacturingKey}),refresh()])
      }:undefined}/>}
  </>
}
function Comparison({assignments,editable,selected,action,agreed}:{
  assignments:Assignment[];editable:boolean;selected:boolean;action:(operation:string,payload?:Json)=>Promise<void>
  agreed?:(assignment:string,price:number,days:number,reference:string)=>Promise<void>
}) {
  const [edit,setEdit]=useState<{id:string;operation:'withdraw'|'clarify'|'select_vendor'|'fulfilment'|'agreed'}>()
  const {busy,error,run}=useTask()
  const active=assignments.find(item=>item.id===edit?.id)
  return <AdminSection title="Vendor quotation comparison">
    <div className="admin-table-wrap"><table className="admin-table studio-manufacturing-table">
      <thead><tr>{['Vendor','Assignment','Manufacturing','Materials','Customisation','Vendor total','Estimated completion',
        'Capacity','Previous orders','Actions'].map(title=><th key={title}>{title}</th>)}</tr></thead>
      <tbody>{assignments.map(item=>{
        const bid=item.quotes[0]
        return <tr key={item.id}><td>{item.vendor_name}{bid&&<small>Quote {bid.version} · Valid through {dateLabel(bid.valid_until)}</small>}</td>
          <td><Status value={item.status}/></td><td>{money(bid?.items.manufacturing)}</td><td>{money(bid?.items.material)}</td>
          <td>{money(bid?.items.customisation)}</td><td>{money(bid?.total_paise)}</td><td>{dateLabel(bid?.estimated_completion_on)}{bid&&<small>{bid.production_days} production days</small>}</td>
          <td>{item.capacity??'—'} / month</td><td>{item.previous_completed} completed
            {item.previous_measured>0&&<small>{item.previous_on_time} / {item.previous_measured} on time</small>}</td>
          <td>{editable&&item.status==='quoted'&&!selected&&bid&&bid.valid_until>=today()&&
            <button type="button" className="admin-button primary" onClick={()=>setEdit({id:item.id,operation:'select_vendor'})}>Select vendor</button>}
            {editable&&agreed&&!selected&&item.status==='accepted'&&<button type="button" className="admin-button primary"
              onClick={()=>setEdit({id:item.id,operation:'agreed'})}>Select at agreed supply price</button>}
            {editable&&['invited','accepted','quoted','selected'].includes(item.status)&&<>
              <button type="button" className="admin-button" onClick={()=>setEdit({id:item.id,operation:'clarify'})}>Update instructions</button>
              <button type="button" className="admin-button" onClick={()=>setEdit({id:item.id,operation:'withdraw'})}>Withdraw</button>
            </>}
            {editable&&item.status==='selected'&&item.supports_fulfilment&&<button type="button" className="admin-button"
              onClick={()=>setEdit({id:item.id,operation:'fulfilment'})}>{item.vendor_fulfilment?'Use Factory1800 fulfilment':'Approve vendor fulfilment'}</button>}
          </td></tr>
      })}</tbody>
    </table></div>
    <div className="studio-capability-review-list">{assignments.map(item=><details key={item.id}>
      <summary>{item.vendor_name} · assignment and quote history</summary>
      <p className="studio-preserve-lines">{item.instructions}</p>
      {item.information_request&&<p>Vendor question · {item.information_request}</p>}
      {item.vendor_response&&<p>{item.vendor_response}</p>}
      {item.quotes.map(quote=><p key={quote.id}>Version {quote.version} · {money(quote.total_paise)} · {quote.terms}</p>)}
    </details>)}</div>
    {edit&&active&&<form className="studio-management-form studio-decision" key={edit.id+edit.operation} onSubmit={event=>{
      event.preventDefault();const values=new FormData(event.currentTarget)
      void run(async()=>{
        if(edit.operation==='agreed'&&agreed) await agreed(edit.id,Math.round(Number(readField(values,'price'))*100),
          Number(readField(values,'days')),readField(values,'agreement'))
        else await action(edit.operation,{assignment_id:edit.id,note:readField(values,'note'),vendor_fulfilment:!active.vendor_fulfilment})
        setEdit(undefined)
      })
    }}>
      <h3>{edit.operation==='agreed'?'Record agreed supplier price':edit.operation==='select_vendor'?'Confirm manufacturing selection':edit.operation==='fulfilment'?'Confirm fulfilment method':
        edit.operation==='withdraw'?'Withdraw assignment':'Update manufacturing instructions'} · {active.vendor_name}</h3>
      {edit.operation==='agreed'&&<>
        <label>Agreed supply price (₹)<input name="price" type="number" min=".01" max="100000000" step=".01" required/></label>
        <label>Production days<input name="days" type="number" min="1" max="730" required/></label>
        <label>Agreement reference or terms<textarea name="agreement" minLength={5} maxLength={4000} required/></label>
        <label className="studio-manage-check"><input type="checkbox" required/>The vendor has agreed to this price and production time.</label>
      </>}
      {['withdraw','clarify'].includes(edit.operation)&&<label>{edit.operation==='withdraw'?'Reason':'Instructions'}
        <textarea name="note" required maxLength={edit.operation==='withdraw'?2000:5000} defaultValue={edit.operation==='clarify'?active.instructions:''}/></label>}
      <div className="studio-management-actions"><button type="submit" className="admin-button primary" disabled={busy}>Confirm</button>
        <button type="button" className="admin-button" disabled={busy} onClick={()=>setEdit(undefined)}>Cancel</button></div>
    </form>}
    <ErrorText error={error}/>
  </AdminSection>
}

export default function Manufacturers() {
  const data=useQuery({queryKey:[...manufacturingKey,'admin'],queryFn:()=>manufacturing.admin(),retry:false})
  const refresh=()=>data.refetch()
  return <>
    <AdminHeader title="Studio manufacturers"/>
    <ErrorText error={data.error}/>
    {data.isLoading&&<p role="status">Loading manufacturing profiles…</p>}
    {data.data&&<>
      <AdminSection title="Vendor eligibility">
        {!data.data.vendors.length&&<p>No capability profiles have been submitted.</p>}
        <div className="studio-capability-review-list">{data.data.vendors.map(item=><CapabilityReview key={item.id} vendor={item}
          categories={data.data?.categories??[]} refresh={refresh}/>)}</div>
      </AdminSection>
      <TemplateEditor categories={data.data.categories??[]} refresh={refresh}/>
    </>}
  </>
}

function CapabilityReview({vendor,categories,refresh}:{vendor:VendorChoice;categories:CategoryChoice[];refresh:()=>Promise<unknown>}) {
  const c=vendor.capabilities
  const {busy,error,run}=useTask()
  return <details>
    <summary>{vendor.name} · {c.approval_status}</summary>
    <p className="studio-preserve-lines">{c.business_profile}</p>
    <dl className="studio-brief-fields">
      <div><dt>Vendor account</dt><dd>{vendor.vendor_status}</dd></div>
      <div><dt>Categories</dt><dd>{categories.filter(item=>c.categories.includes(item.id)).map(item=>item.label).join(', ')}</dd></div>
      <div><dt>Capabilities</dt><dd>{c.capabilities.join(', ')}</dd></div><div><dt>Materials</dt><dd>{c.materials.join(', ')}</dd></div>
      <div><dt>Services</dt><dd>{c.services.join(', ')}</dd></div><div><dt>Minimum quantity</dt><dd>{c.minimum_quantity}</dd></div>
      <div><dt>Lead time</dt><dd>{c.production_days} days</dd></div><div><dt>Monthly capacity</dt><dd>{c.monthly_capacity}</dd></div>
      <div><dt>Service availability</dt><dd>{c.available?'Available':'Paused'}</dd></div>
      <div><dt>Vendor fulfilment capability</dt><dd>{c.supports_fulfilment?'Declared':'Unavailable'}</dd></div>
    </dl>
    {c.review_note&&<p>{c.review_note}</p>}<Evidence files={c.files}/>
    {c.approval_status==='pending'&&vendor.vendor_status==='approved'&&<form className="studio-management-form" onSubmit={event=>{
      event.preventDefault()
      const clicked=(event.nativeEvent as SubmitEvent).submitter as HTMLButtonElement|null
      const data=new FormData(event.currentTarget)
      void run(async()=>{await manufacturing.review(vendor.id,clicked?.value==='approve',readField(data,'note'));await refresh()})
    }}>
      <label>Review note (required for rejection)<textarea name="note" maxLength={2000}/></label>
      <div className="studio-management-actions">
        <button value="approve" type="submit" className="admin-button primary" disabled={busy}>Approve manufacturer</button>
        <button value="reject" type="submit" className="admin-button" disabled={busy}>Reject capabilities</button>
      </div>
    </form>}
    <ErrorText error={error}/>
  </details>
}

function TemplateEditor({categories,refresh}:{categories:CategoryChoice[];refresh:()=>Promise<unknown>}) {
  const [selected,setSelected]=useState('')
  const category=categories.find(item=>item.id===selected)??categories[0]
  return <AdminSection title="Production plans by category">
    <div className="studio-management-form"><label>Studio category<select value={category?.id??''} onChange={event=>setSelected(event.target.value)}>
      {categories.map(item=><option key={item.id} value={item.id}>{item.label}</option>)}
    </select></label></div>
    {category&&<PlanForm key={category.id} category={category} refresh={refresh}/>}
  </AdminSection>
}
function PlanForm({category,refresh}:{category:CategoryChoice;refresh:()=>Promise<unknown>}) {
  const [plan,setPlan]=useState(category.stages??stages.map(([stage])=>stage))
  const [inspected,setInspected]=useState(category.inspection_required??true)
  const [notice,setNotice]=useState('')
  const {busy,error,run}=useTask()
  function toggle(value:string,checked:boolean) {
    setNotice('')
    setPlan(current=>checked?[...current,value]:current.filter(key=>key!==value))
  }
  const ordered=stages.map(([stage])=>stage).filter(stage=>plan.includes(stage))
  return <form className="studio-management-form" onSubmit={(event:FormEvent<HTMLFormElement>)=>{
    event.preventDefault();void run(async()=>{
      await manufacturing.template(category.id,ordered,inspected);await refresh();setNotice('Production plan saved for new confirmations.')
    })
  }}>
    <label className="studio-manage-check"><input type="checkbox" checked={inspected} onChange={event=>{
      setInspected(event.target.checked);if(event.target.checked&&!plan.includes('quality_inspection'))toggle('quality_inspection',true)
    }}/> Require an approved quality inspection before dispatch</label>
    <fieldset className="studio-builder-field"><legend>Stages in production order</legend><ol className="studio-management-history">
      {stages.map(([stage,label])=><li key={stage}><label className="studio-manage-check">
        <input type="checkbox" checked={plan.includes(stage)} disabled={requiredStages.includes(stage)||(stage==='quality_inspection'&&inspected)}
          onChange={event=>toggle(stage,event.target.checked)}/>{label}</label></li>)}
    </ol></fieldset>
    <button type="submit" className="admin-button primary" disabled={busy}>Save production plan</button>
    {notice&&<p role="status">{notice}</p>}<ErrorText error={error}/>
  </form>
}

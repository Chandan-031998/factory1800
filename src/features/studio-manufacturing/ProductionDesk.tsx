import { useState, type FormEvent } from 'react'
import { useAuth } from '../../context/AuthContext'
import { AdminSection, ErrorText, Status } from '../studio-management/shared'
import { dateLabel, money, paise } from '../studio-management/format'
import { useTask } from '../studio-management/useTask'
import type { Json } from '../../types/database.types'
import { inspections, manufacturing, type Production, type Settlement, type Shipment } from './api'
import { readField, safeTracking, stageName, today } from './format'
import { Evidence } from './Evidence'
import { SettlementTools } from '../studio-commerce/SettlementTools'
import './manufacturing.css'

const progressKinds = [
  ['progress','Progress note'],['shortage','Material shortage'],['extension','Deadline extension'],['issue','Manufacturing issue'],
  ['extra_charge','Additional charge'],
] as const

type Produce = (operation:string,payload?:Json) => Promise<unknown>
type Refresh = () => Promise<unknown>

export function ShipmentTracking({shipment}: {shipment:Shipment}) {
  const url=safeTracking(shipment.tracking_url)
  return <dl className="studio-brief-fields">
    <div><dt>Courier</dt><dd>{shipment.courier??'—'}</dd></div>
    <div><dt>Tracking number</dt><dd>{shipment.tracking_number??'—'}</dd></div>
    <div><dt>Dispatched</dt><dd>{dateLabel(shipment.dispatched_on)}</dd></div>
    <div><dt>Estimated delivery</dt><dd>{dateLabel(shipment.estimated_delivery)}</dd></div>
    <div><dt>Delivered</dt><dd>{dateLabel(shipment.delivered_on)}</dd></div>
    {url&&<div><dt>Shipment tracking</dt><dd><a className="text-link" href={url} target="_blank" rel="noopener noreferrer">Track shipment</a></dd></div>}
  </dl>
}

export function ProductionDesk({order,admin,refresh}: {order:Production;admin:boolean;refresh:Refresh}) {
  const {busy,error,run}=useTask()
  const active=order.status==='in_production'&&Boolean(order.released_at)
  const following=order.stages[order.stages.indexOf(order.stage)+1]
  const pending=order.inspections.find(item=>item.status==='pending')
  const passed=order.inspections[0]?.status==='passed'
  const qaBlocked=(order.stage==='quality_inspection'||(following==='ready_for_dispatch'&&order.inspection_required))&&!passed
  const stageIndex=order.stages.indexOf(order.stage)
  const canAdvance=following&&!['shipped','delivered','completed'].includes(following)
  const canShip=admin||order.fulfilment_mode==='vendor'
  const runAction:Produce=(operation,payload={})=>run(async()=>{const result=await manufacturing.production(order.id,operation,payload);await refresh();return result})
  return <>
    <AdminSection title="Production stages">
      <p><strong>{stageName(order.stage)}</strong> · {order.fulfilment_mode==='vendor'?'Vendor-managed fulfilment':'Factory1800 fulfilment'}</p>
      {order.planned_delivery_date&&<p>Planned delivery {dateLabel(order.planned_delivery_date)}</p>}
      <ol className="studio-production-stages" aria-label="Production stage progress">{order.stages.map((stage,index)=>
        <li key={stage} aria-current={stage===order.stage?'step':undefined} data-complete={index<stageIndex}>{stageName(stage)}</li>)}</ol>
      {active&&canAdvance&&<button type="button" className="admin-button primary" disabled={busy||qaBlocked}
        onClick={()=>void runAction('advance',{stage:following})}>Move to {stageName(following).toLowerCase()}</button>}
      {active&&qaBlocked&&<p>Quality approval is required before the next stage.</p>}
      {active&&admin&&following==='completed'&&<ConfirmComplete busy={busy} action={runAction}/>}
      <ErrorText error={error}/>
    </AdminSection>
    <Progress order={order} active={active} admin={admin} refresh={refresh} action={runAction} busy={busy}/>
    {(order.stage==='quality_inspection'||order.inspections.length>0)&&
      <Quality order={order} active={active} admin={admin} pending={pending?.id} refresh={refresh} action={runAction} busy={busy}/>}
    {(order.shipment||order.stage==='ready_for_dispatch'||(admin&&order.fulfilment_mode==='vendor'&&active))&&
      <Shipping order={order} active={active} admin={admin} canShip={canShip} action={runAction} busy={busy}/>}
    {order.settlement&&<SettlementCard settlement={order.settlement} admin={admin} status={order.status} action={runAction} busy={busy}/>}
  </>
}
function ConfirmComplete({busy,action}:{busy:boolean;action:Produce}) {
  const [choose,setChoose]=useState(false)
  return choose?<div className="studio-decision"><p>Complete this delivered production order?</p><div className="studio-management-actions">
    <button type="button" className="admin-button primary" disabled={busy} onClick={()=>void action('complete')}>Confirm completion</button>
    <button type="button" className="admin-button" disabled={busy} onClick={()=>setChoose(false)}>Cancel</button>
  </div></div>:<button type="button" className="admin-button primary" onClick={()=>setChoose(true)}>Complete production</button>
}
function Progress({order,active,admin,refresh,action,busy}:{
  order:Production;active:boolean;admin:boolean;refresh:Refresh;action:Produce;busy:boolean
}) {
  const {user}=useAuth()
  const [kind,setKind]=useState('progress')
  const [review,setReview]=useState<string|null>(null)
  const [inputError,setInputError]=useState<unknown>()
  async function submit(event:FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const form=event.currentTarget
    const fields=new FormData(form)
    setInputError(undefined)
    const amount=readField(fields,'amount')
    let amountPaise:number|null=null
    try { if(amount)amountPaise=paise(amount) } catch(error) { setInputError(error);return }
    const result=await action(kind,{note:readField(fields,'note'),requested_date:readField(fields,'date'),amount_paise:amountPaise})
    if(result){form.reset();setKind('progress')}
  }
  return <AdminSection title="Production updates">
    {!order.updates.length&&<p>No updates yet.</p>}
    <ol className="studio-message-list">{order.updates.map(update=><li key={update.id}>
      <div className="studio-message-meta"><strong>{progressKinds.find(([key])=>key===update.kind)?.[1]??stageName(update.stage)}</strong>
        <span>{dateLabel(update.created_at,true)} · {update.review_status}</span></div>
      <p className="studio-preserve-lines">{update.body}</p>
      {update.requested_date&&<p>Requested deadline {dateLabel(update.requested_date)}</p>}
      {update.amount_paise!=null&&<p>Requested charge {money(update.amount_paise)}</p>}
      {update.review_note&&<p className="studio-preserve-lines">{update.review_note}</p>}
      <Evidence files={update.files} refresh={refresh}
        owner={active&&update.created_by===user?.id&&progressKinds.some(([key])=>key===update.kind)?{kind:'progress',id:update.id}:undefined}/>
      {admin&&active&&update.review_status==='pending'&&(review===update.id?<form className="studio-management-form" onSubmit={event=>{
        event.preventDefault()
        const clicked=(event.nativeEvent as SubmitEvent).submitter as HTMLButtonElement|null
        const form=new FormData(event.currentTarget)
        void action(clicked?.value==='reject'?'reject_change':'approve_change',{id:update.id,note:readField(form,'note')})
          .then(result=>{if(result)setReview(null)})
      }}>
        <label>Review note<textarea name="note" required maxLength={2000}/></label><div className="studio-management-actions">
          <button type="submit" className="admin-button primary" value="approve" disabled={busy}>Approve change</button>
          <button type="submit" className="admin-button" value="reject" disabled={busy}>Reject change</button>
        </div>
      </form>:<button type="button" className="admin-button" onClick={()=>setReview(update.id)}>Review change</button>)}
    </li>)}</ol>
    {active&&<form className="studio-management-form" onSubmit={event=>void submit(event)}>
      <label>Update type<select value={kind} onChange={event=>setKind(event.target.value)}>
        {progressKinds.filter(([key])=>key!=='extra_charge'||order.settlement).map(([key,label])=><option key={key} value={key}>{label}</option>)}
      </select></label>
      <label>Update note<textarea name="note" required maxLength={4000}/></label>
      {kind==='extension'&&<label>Requested deadline<input name="date" type="date" required/></label>}
      {kind==='extra_charge'&&<label>Additional charge (₹)<input name="amount" type="number" min=".01" step=".01" required/></label>}
      <ErrorText error={inputError}/>
      <button type="submit" className="admin-button" disabled={busy}>Record update</button>
    </form>}
  </AdminSection>
}

function Quality({order,active,admin,pending,refresh,action,busy}:{
  order:Production;active:boolean;admin:boolean;pending?:string;refresh:Refresh;action:Produce;busy:boolean
}) {
  const {user}=useAuth()
  return <AdminSection title="Quality inspection">
    {order.inspections.length===0&&<p>No inspections recorded.</p>}
    <ol className="studio-message-list">{order.inspections.map(inspection=><li key={inspection.id}>
      <div className="studio-message-meta"><Status value={inspection.status}/><time dateTime={inspection.created_at}>{dateLabel(inspection.created_at,true)}</time></div>
      <dl className="studio-brief-fields">{inspections.map(([key,label])=><div key={key}><dt>{label}</dt><dd>{stageName(inspection.checks[key]??'—')}</dd></div>)}</dl>
      {inspection.defects&&<p>Defects · {inspection.defects}</p>}{inspection.notes&&<p>{inspection.notes}</p>}
      {inspection.review_note&&<p>{inspection.review_note} · {dateLabel(inspection.reviewed_at,true)}</p>}
      <Evidence files={inspection.files} refresh={refresh} owner={active&&inspection.status==='pending'&&(admin||inspection.created_by===user?.id)?{kind:'inspection',id:inspection.id}:undefined}/>
      {active&&admin&&inspection.status==='pending'&&<form className="studio-management-form" onSubmit={event=>{
        event.preventDefault()
        const form=new FormData(event.currentTarget)
        void action('inspection_review',{id:inspection.id,outcome:readField(form,'outcome'),note:readField(form,'note')})
      }}>
        <label>Inspection outcome<select name="outcome"><option value="passed">Passed</option><option value="failed">Failed</option>
          <option value="rework_required">Rework required</option></select></label>
        <label>Inspection review note<textarea name="note" required maxLength={2000}/></label>
        <button type="submit" className="admin-button primary" disabled={busy}>Record QA decision</button>
      </form>}
    </li>)}</ol>
    {active&&order.stage==='quality_inspection'&&!pending&&order.inspections[0]?.status!=='passed'&&
      <form className="studio-management-form" onSubmit={event=>{
        event.preventDefault()
        const form=new FormData(event.currentTarget)
        void action('inspect',{checks:Object.fromEntries(inspections.map(([key])=>[key,readField(form,key)])),
          defects:readField(form,'defects'),note:readField(form,'note')})
      }}>
        <div className="studio-management-fields">{inspections.map(([key,label])=><label key={key}>{label}
          <select name={key} required defaultValue=""><option value="" disabled>Select result</option><option value="pass">Pass</option>
            <option value="fail">Fail</option><option value="not_applicable">Not applicable</option></select></label>)}</div>
        <label>Defects<textarea name="defects" maxLength={3000}/></label><label>Inspection notes<textarea name="note" maxLength={3000}/></label>
        <button type="submit" className="admin-button primary" disabled={busy}>Submit inspection for review</button>
      </form>}
  </AdminSection>
}

function Shipping({order,active,admin,canShip,action,busy}:{
  order:Production;active:boolean;admin:boolean;canShip:boolean;action:Produce;busy:boolean
}) {
  const ship=order.shipment
  const destination=ship?.dispatch_address
  return <AdminSection title="Shipping and delivery">
    {destination&&<address>{destination.recipient}<br/>{destination.address}<br/>{destination.city}, {destination.state} {destination.pin}<br/>{destination.phone}</address>}
    {ship?.dispatched_on&&<ShipmentTracking shipment={ship}/>}
    {active&&admin&&order.fulfilment_mode==='vendor'&&!ship?.dispatched_on&&<form className="studio-management-form" onSubmit={event=>{
      event.preventDefault()
      const fields=new FormData(event.currentTarget)
      void action('dispatch_address',Object.fromEntries(['recipient','phone','address','city','state','pin'].map(key=>[key,readField(fields,key)])))
    }}>
      <p>Share the verified delivery address with only the assigned fulfilment vendor.</p>
      <div className="studio-management-fields">
        {([['recipient','Recipient'],['phone','Delivery phone'],['address','Street address'],['city','City'],['state','State'],['pin','PIN code']] as const)
          .map(([key,label])=><label key={key}>{label}<input name={key} defaultValue={destination?.[key]??''} required maxLength={key==='address'?300:120}/></label>)}
      </div><button type="submit" className="admin-button" disabled={busy}>Save authorised dispatch address</button>
    </form>}
    {active&&canShip&&order.stage==='ready_for_dispatch'&&(order.fulfilment_mode==='factory'||destination)&&
      <form className="studio-management-form" onSubmit={event=>{
        event.preventDefault();const form=new FormData(event.currentTarget)
        void action('dispatch',Object.fromEntries(['courier','tracking_number','tracking_url','dispatch_date','estimated_delivery']
          .map(key=>[key,readField(form,key)])))
      }}>
        <div className="studio-management-fields">
          <label>Courier<input name="courier" required maxLength={120}/></label>
          <label>Tracking number<input name="tracking_number" required maxLength={160}/></label>
          <label>HTTPS tracking URL<input name="tracking_url" type="url" maxLength={1000}/></label>
          <label>Dispatch date<input name="dispatch_date" type="date" required defaultValue={today()}/></label>
          <label>Estimated delivery<input name="estimated_delivery" type="date" required/></label>
        </div>
        <button type="submit" className="admin-button primary" disabled={busy}>Record dispatch</button>
      </form>}
    {active&&canShip&&order.stage==='shipped'&&<form className="studio-management-form" onSubmit={event=>{
      event.preventDefault();void action('deliver',{delivered_on:readField(new FormData(event.currentTarget),'delivered_on')})
    }}>
      <label>Delivered on<input name="delivered_on" type="date" required defaultValue={today()}/></label>
      <button type="submit" className="admin-button primary" disabled={busy}>Confirm delivery</button>
    </form>}
    {!ship?.dispatched_on&&!canShip&&<p>Factory1800 will record dispatch and tracking.</p>}
    {!ship?.dispatched_on&&order.fulfilment_mode==='vendor'&&!destination&&!admin&&<p>The verified delivery address is pending.</p>}
  </AdminSection>
}

export function SettlementCard({settlement,admin=false,status,action,busy=false}:{
  settlement:Settlement;admin?:boolean;status:string;action?:Produce;busy?:boolean
}) {
  const [amountError,setAmountError]=useState<unknown>()
  return <AdminSection title="Vendor earnings and settlement">
    <dl className="studio-brief-fields">{([
      ['Agreed manufacturing cost',settlement.agreed_paise],['Approved additional charges',settlement.additional_paise],
      ['Vendor advance',settlement.advance_paise],['Payable',settlement.payable_paise],['Paid',settlement.paid_paise],
      ['Outstanding',settlement.outstanding_paise],
    ] as const).map(([label,value])=><div key={label}><dt>{label}</dt><dd>{money(value)}</dd></div>)}
      <div><dt>Settlement status</dt><dd><Status value={settlement.status}/></dd></div>
    </dl>
    {settlement.payments.length>0&&<ul className="studio-management-history">{settlement.payments.map(item=>
      <li key={item.id}><strong>{money(item.amount_paise)} · {item.kind}</strong> · {item.reference} · {dateLabel(item.recorded_at,true)}</li>)}</ul>}
    <SettlementTools settlement={settlement} admin={admin}/>
    {admin&&action&&settlement.outstanding_paise>0&&['in_production','completed'].includes(status)&&
      <form className="studio-management-form" onSubmit={event=>{
        event.preventDefault()
        const form=event.currentTarget
        const data=new FormData(form)
        setAmountError(undefined)
        try{
          void action('settlement_payment',{amount_paise:paise(readField(data,'amount')),kind:readField(data,'kind'),note:readField(data,'reference')})
            .then(result=>{if(result)form.reset()})
        }catch(reason){setAmountError(reason)}
      }}>
        <p>Record an actual payment after verifying the transfer.</p>
        <div className="studio-management-fields"><label>Payment type<select name="kind"><option value="advance">Advance</option>
          {status==='completed'&&<option value="balance">Balance</option>}</select></label>
          <label>Paid amount (₹)<input name="amount" type="number" min=".01" max={settlement.outstanding_paise/100} step=".01" required/></label>
          <label>Transfer reference<input name="reference" required maxLength={160}/></label></div>
        <button type="submit" className="admin-button primary" disabled={busy}>Record vendor payment</button>
        <ErrorText error={amountError}/>
      </form>}
  </AdminSection>
}

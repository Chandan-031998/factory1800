import {useRef,useState,type FormEvent} from 'react'
import {Link} from 'react-router-dom'
import {useMutation,useQuery,useQueryClient} from '@tanstack/react-query'
import {AdminPagination} from '../../components/admin/AdminPagination'
import {requireSupabase} from '../../lib/supabase'
import {newRequestId} from '../../lib/requestId'
import {logisticsOrderPath} from '../../lib/logisticsRoutes'

type Kind='proof'|'exception'|'reverse'
type Case={
  id:string;kind:Kind;status:string;revision:number;attempt:number;partner:string;tracking_number:string
  order_id:string;order_number:string;package_id:string|null;return_id:string|null;is_current:boolean
  details:Record<string,string|boolean|null>;updated_at:string
  history:{operation:string;actor:string;action:string;occurred_at:string;evidence_path:string|null;request:{details?:Record<string,string>}}[]
}
const names:Record<string,string>={submitted:'Awaiting review',verified:'Verified delivered',correction:'Correction requested',
  rto_authorized:'Return authorized',rto_acknowledged:'Return acknowledged',rto_transit:'Return in transit',
  rto_handover:'Warehouse handover reported',rto_received:'Warehouse receipt verified',
  reverse_handover:'Warehouse handover reported',received:'Warehouse receipt verified'}
const label=(value:string)=>names[value]??value.replaceAll('_',' ').replace(/^./,first=>first.toUpperCase())
const time=(value:string)=>new Date(value).toLocaleString('en-IN')
const statuses:Record<Kind,string[]>={
  proof:['submitted','verified','rejected','correction'],
  exception:['reported','investigating','reattempt','rto_authorized','rto_acknowledged','rto_transit','rto_handover','rto_received'],
  reverse:['assigned','accepted','declined','available','collected','reverse_transit','reverse_handover','received'],
}

export function LogisticsDeliveryReview({kind,target,onSaved}:{kind:Kind;target?:string;onSaved?:()=>void}) {
  const [status,setStatus]=useState('')
  const [page,setPage]=useState(1)
  const records=useQuery({queryKey:['admin','lp3',kind,target,page,status],retry:false,refetchInterval:15_000,
    queryFn:async()=>{
      const {data,error}=await requireSupabase().rpc('core_lp3_admin_cases',{kind,page,status,...(target?{target}:{})})
      if(error)throw new Error(error.message)
      return data as unknown as {count:number;rows:Case[]}
    }})
  const title=kind==='proof'?'Delivery proof review':kind==='exception'?'Partner exception reports':'Partner reverse pickup'
  return <section className="admin-panel">
    <h2>{title}</h2>
    {!target&&<label className="admin-field">Review status<select value={status} onChange={event=>{setStatus(event.target.value);setPage(1)}}>
      <option value="">All statuses</option>{statuses[kind].map(value=><option value={value} key={value}>{label(value)}</option>)}
    </select></label>}
    {records.isPending&&<p role="status">Loading {title.toLowerCase()}…</p>}
    {records.error&&<p role="alert" className="admin-error">{records.error.message}
      <button type="button" className="admin-button" onClick={()=>void records.refetch()}>Retry</button></p>}
    {records.data&&!records.data.count&&<p>No matching records.</p>}
    {records.data?.rows?.map(row=><details className="admin-assignment-card" key={row.id}>
      <summary>{row.tracking_number} · {label(row.status)}</summary>
      <CaseReview row={row} onSaved={onSaved}/>
    </details>)}
    {Boolean(records.data&&records.data.count>25)&&<AdminPagination page={page} count={records.data!.count} size={25} change={setPage}/>}
  </section>
}

const prompts:Record<string,string>={
  approve:'Approve delivery',reject:'Reject proof',correction:'Request corrections',investigate:'Investigate exception',
  reattempt:'Approve reattempt',rto_authorize:'Authorize return to origin',rto_receive:'Verify warehouse receipt',
  reverse_receive:'Verify warehouse receipt',
}
function CaseReview({row,onSaved}:{row:Case;onSaved?:()=>void}) {
  const query=useQueryClient()
  const attempt=useRef<{signature:string;operation:string}|null>(null)
  const [preview,setPreview]=useState('')
  const [result,setResult]=useState('')
  const actions=row.kind==='proof'&&row.status==='submitted'?['approve','reject','correction']
    :row.kind==='exception'&&row.status==='reported'?['investigate','reattempt','rto_authorize']
    :row.kind==='exception'&&row.status==='investigating'?['reattempt','rto_authorize']
    :row.kind==='exception'&&row.status==='rto_handover'?['rto_receive']
    :row.kind==='reverse'&&row.status==='reverse_handover'?['reverse_receive']:[]
  const save=useMutation({
    mutationFn:async ({action,details}:{action:string;details:Record<string,string>})=>{
      const signature=JSON.stringify([row.revision,action,details])
      if(attempt.current?.signature!==signature)attempt.current={signature,operation:newRequestId()}
      const {error}=await requireSupabase().rpc('core_lp3_action',{
        target:row.id,kind:row.kind,operation:attempt.current.operation,action,version:row.revision,details})
      if(error)throw new Error(error.message)
    },
    onSuccess:()=>{
      attempt.current=null
      setResult('Decision recorded.')
      onSaved?.()
      void query.invalidateQueries({queryKey:['admin']})
    },
    onError:()=>void query.invalidateQueries({queryKey:['admin','lp3']}),
  })
  const sign=useMutation({mutationFn:async(path:string)=>{
    const {data,error}=await requireSupabase().storage.from('logistics-evidence').createSignedUrl(path,120)
    if(error)throw new Error(error.message)
    return data.signedUrl
  },onSuccess:setPreview})
  function submit(event:FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const form=new FormData(event.currentTarget)
    const action=String(form.get('decision'))
    const details={note:String(form.get('note')).trim(),...(form.get('retry_on')?{retry_on:String(form.get('retry_on'))}:{})}
    save.mutate({action,details})
  }
  const [decision,setDecision]=useState('')
  return <>
    {row.details.evidence_type==='delivery_otp'&&<p>Customer delivery code verified. Review the parcel before approving delivery.</p>}
    <p>{row.partner} · {time(row.updated_at)} · <Link to={row.return_id?`/admin/logistics/returns?selected=${row.return_id}`:
      logisticsOrderPath(row.order_id,row.package_id)}>{row.order_number}</Link></p>
    {row.attempt>0&&<p>Delivery attempt {row.attempt}</p>}
    <dl>
      {Object.entries(row.details).filter(([,value])=>value!==null).map(([key,value])=>
        <div key={key}><dt>{label(key)}</dt><dd>{key.endsWith('_at')?time(String(value)):typeof value==='boolean'?'Yes':label(String(value))}</dd></div>)}
    </dl>
    <details><summary>History and evidence</summary><ul>
      {row.history.map(event=><li key={event.operation}>{label(event.action)} · {time(event.occurred_at)} · {event.actor}
        {event.request.details?.note&&<p>{event.request.details.note}</p>}
        {event.evidence_path&&<button type="button" className="admin-button" disabled={sign.isPending}
          onClick={()=>sign.mutate(event.evidence_path!)}>Prepare private evidence preview</button>}
      </li>)}
    </ul></details>
    {preview&&<p><a href={preview} target="_blank" rel="noreferrer">Open evidence preview</a></p>}
    {(save.error??sign.error)&&<p role="alert" className="admin-error">{(save.error??sign.error)?.message}</p>}
    {result&&<p role="status">{result}</p>}
    {row.is_current&&actions.length>0&&<form className="admin-form" onSubmit={submit}>
      <label className="admin-field">Decision<select name="decision" required value={decision} onChange={event=>setDecision(event.target.value)}>
        <option value="">Select decision</option>{actions.map(action=><option key={action} value={action}>{prompts[action]}</option>)}
      </select></label>
      {decision==='reattempt'&&<label className="admin-field">Reattempt date<input type="date" name="retry_on" required/></label>}
      <label className="admin-field full">{decision==='rto_authorize'?'Return instructions':decision==='correction'||decision==='reject'?'Feedback for the partner':'Decision note'}
        <textarea name="note" minLength={4} maxLength={1200} required/></label>
      <label className="admin-check full"><input type="checkbox" required/>I verified the evidence or physical custody for this decision.</label>
      <button className="admin-button primary" disabled={save.isPending}>Save decision</button>
    </form>}
  </>
}

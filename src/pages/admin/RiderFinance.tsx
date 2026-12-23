import {useRef,useState,type FormEvent} from 'react'
import {useMutation,useQuery,useQueryClient} from '@tanstack/react-query'
import {requireSupabase} from '../../lib/supabase'
import {newRequestId} from '../../lib/requestId'
import {formatPrice} from '../../lib/format'
import {rupeesToPaise} from '../../services/logistics'
import type {Json} from '../../types/database.types'
import {downloadAdminCsv} from '../../lib/adminTable'

type Rates={delivery_paise:number|null;reverse_paise:number|null;hold_days:number;require_otp:boolean}
type Collection={order_id:string;order_number:string;tracking_number:string;expected_paise:number;reported_paise:number|null;
  channel:'cash'|'upi'|null;received_paise:number;cash_held_paise:number;state:string;receipts:{reference:string;amount_paise:number;path:string}[]}
type Finance={
  riders:{id:string;name:string}[];rates:Rates|null;summary:Record<string,number|string>|null;
  balances:Record<string,number>|null;collection_enabled:boolean;merchant_account:string|null;
  candidates:{id:string;order_number:string;tracking_number:string}[];collections:Collection[];
}
const money=(amount:number|null|undefined)=>amount==null?'—':formatPrice(amount/100)
const metrics=[['assigned','Assigned parcels'],['delivered','Delivered parcels'],['verified','Staff or system verified'],
  ['otp_verified','OTP-verified deliveries'],['eligible_deliveries','Eligible delivery charges'],['eligible_reverse_pickups','Eligible reverse pickups'],
  ['eligible_paise','Unbatched eligible earnings'],['proposed_paise','Proposed statements'],['approved_paise','Approved earnings'],
  ['paid_paise','Recorded payouts'],['outstanding_paise','Total outstanding balance'],
  ['cash_held_paise','Reported cash held'],['cash_deposited_paise','Verified cash deposits'],['upi_received_paise','Verified UPI credits'],
  ['discrepancies','Open discrepancies'],['held_deliveries','Unbatched deliveries on hold']] as const

export function RiderFinance() {
  const [partner,setPartner]=useState('')
  const [period,setPeriod]=useState('weekly')
  const client=useQueryClient()
  const last=useRef<{signature:string;operation:string;path?:string}|null>(null)
  const [preview,setPreview]=useState<{path:string;url:string}|null>(null)
  const data=useQuery({queryKey:['hd5-finance',partner,period],retry:false,queryFn:async()=>{
    const {data,error}=await requireSupabase().rpc('core_hd5_admin',{action:'read',details:{partner_id:partner||null,period}})
    if(error)throw new Error(error.message)
    return data as unknown as Finance
  }})
  const save=useMutation({mutationFn:async(input:{action:string;target:string;details:Json;file?:File})=>{
    if(input.action==='rates'){
      const {error}=await requireSupabase().rpc('core_hd5_admin',{action:'rates',details:input.details})
      if(error)throw new Error(error.message)
      return
    }
    const db=requireSupabase()
    const signature=JSON.stringify([input.action,input.target,input.details,input.file?.name,input.file?.lastModified,input.file?.size])
    if(last.current?.signature!==signature)last.current={signature,operation:newRequestId()}
    const request=last.current
    let details=input.details
    if(input.file){
      const file=input.file
      if(!['application/pdf','image/jpeg','image/png','image/webp'].includes(file.type)||file.size>10_485_760)
        throw new Error('Choose a PDF, JPEG, PNG or WebP file up to 10 MB.')
      if(!request.path){
        const {data,error}=await db.auth.getUser()
        if(error||!data.user)throw new Error('Sign in before uploading finance evidence.')
        const path=`${data.user.id}/hd5-finance/${input.target}/${request.operation}`
        const uploaded=await db.storage.from('logistics-evidence').upload(path,file)
        if(uploaded.error)throw new Error(uploaded.error.message)
        request.path=path
      }
      details={...(details as Record<string,Json>),evidence_path:request.path}
    }
    const {error}=await db.rpc('core_hd5_collection',{target:input.target,operation_id:request.operation,action:input.action,details})
    if(error)throw new Error(error.message)
  },onSuccess:async()=>{
    last.current=null
    await Promise.all([client.invalidateQueries({queryKey:['hd5-finance']}),client.invalidateQueries({queryKey:['admin','logistics','settlement-candidates']})])
  }})
  const openEvidence=useMutation({mutationFn:async(path:string)=>{
    const {data,error}=await requireSupabase().storage.from('logistics-evidence').createSignedUrl(path,120)
    if(error)throw new Error(error.message)
    return {path,url:data.signedUrl}
  },onSuccess:setPreview})
  function rates(event:FormEvent<HTMLFormElement>){
    event.preventDefault()
    const form=new FormData(event.currentTarget)
    const fee=(name:string)=>String(form.get(name)??'').trim()?rupeesToPaise(form.get(name)):null
    save.mutate({action:'rates',target:partner,details:{partner_id:partner,delivery_paise:fee('delivery'),
      reverse_paise:fee('reverse'),hold_days:Number(form.get('hold_days')),require_otp:form.has('require_otp')}})
  }
  const record=data.data
  return <section className="admin-panel">
    <h2>Rider finance</h2>
    <div className="admin-form">
      <label className="admin-field">Managed rider<select value={partner} onChange={e=>setPartner(e.target.value)}>
        <option value="">Select rider</option>{record?.riders.map(r=><option key={r.id} value={r.id}>{r.name}</option>)}
      </select></label>
      <label className="admin-field">Reporting period<select value={period} onChange={e=>setPeriod(e.target.value)}>
        <option value="daily">Today</option><option value="weekly">This week</option><option value="monthly">This month</option>
      </select></label>
    </div>
    {data.isPending&&<p role="status">Loading rider finance…</p>}
    {(data.error??save.error??openEvidence.error)&&<p role="alert">{(data.error??save.error??openEvidence.error)?.message}</p>}
    {save.isSuccess&&<p role="status">Finance record saved.</p>}
    {record?.summary&&<>
      <p>{record.summary.from} – {record.summary.to} · India time. Outstanding and collection balances are current totals.</p>
      <dl className="admin-form">{metrics.map(([k,label])=>{
        const amount=Number(record.summary?.[k]??record.balances?.[k]??0)
        return <div key={k}><dt>{label}</dt><dd>{k.endsWith('_paise')?money(amount):amount}</dd></div>
      })}</dl>
      <button type="button" className="admin-button" onClick={()=>downloadAdminCsv('rider-finance.csv',
        ['Rider','From','To',...metrics.map(([key,label])=>key.endsWith('_paise')?`${label} (paise)`:label)],
        [[record.riders.find(r=>r.id===partner)?.name??'',String(record.summary?.from),String(record.summary?.to),
          ...metrics.map(([key])=>Number(record.summary?.[key]??record.balances?.[key]??0))]])}>Download rider report</button>
      <form key={`${partner}:${JSON.stringify(record.rates)}`} className="admin-form admin-assignment-card" onSubmit={rates}>
        <h3 className="full">Future assignment rates and settlement holds</h3>
        <label className="admin-field">Standard delivery fee (₹)<input name="delivery" type="number" min="0" step=".01" max="21474836.47"
          defaultValue={record.rates?.delivery_paise==null?'':record.rates.delivery_paise/100} placeholder="Use existing parcel fee"/></label>
        <label className="admin-field">Reverse pickup fee (₹)<input name="reverse" type="number" min="0" step=".01" max="21474836.47"
          defaultValue={record.rates?.reverse_paise==null?'':record.rates.reverse_paise/100} placeholder="Use existing return fee"/></label>
        <label className="admin-field">Hold days<input name="hold_days" type="number" required min="0" max="90" defaultValue={record.rates?.hold_days??0}/></label>
        <label className="admin-check"><input name="require_otp" type="checkbox" defaultChecked={record.rates?.require_otp??false}/>Require verified OTP for forward earnings</label>
        <button className="admin-button primary" disabled={save.isPending}>Save rates and holds</button>
      </form>
      <h3>Doorstep collection reconciliation</h3>
      {!record.collection_enabled&&<p>Doorstep collection is disabled.</p>}
      {record.collection_enabled&&record.candidates.length>0&&<form className="admin-form" onSubmit={e=>{
        e.preventDefault()
        save.mutate({action:'open',target:String(new FormData(e.currentTarget).get('assignment')),details:{}})
      }}>
        <label className="admin-field">Parcel responsible for collection<select name="assignment" required>
          <option value="">Select parcel</option>{record.candidates.map(item=><option key={item.id} value={item.id}>{item.order_number} · {item.tracking_number}</option>)}
        </select></label>
        <button className="admin-button" disabled={save.isPending}>Open collection case</button>
      </form>}
      {record.collections.map(row=><details key={row.order_id} className="admin-assignment-card">
        <summary>{row.order_number} · {row.tracking_number} · {row.state.replaceAll('_',' ')}</summary>
        <p>Expected {money(row.expected_paise)} · Reported {money(row.reported_paise)} · Received {money(row.received_paise)} · {row.channel??'Awaiting channel'}</p>
        {!!row.receipts.length&&<ul>{row.receipts.map(receipt=><li key={receipt.reference}>
          {receipt.reference} · {money(receipt.amount_paise)}{' '}
          {preview?.path===receipt.path?<a href={preview.url} target="_blank" rel="noreferrer">Open private receipt</a>:
            <button type="button" className="admin-button" disabled={openEvidence.isPending}
              onClick={()=>openEvidence.mutate(receipt.path)}>Prepare receipt preview</button>}
        </li>)}</ul>}
        {row.channel&&record.collection_enabled&&row.state!=='verified'&&<form className="admin-form" onSubmit={e=>{
          e.preventDefault()
          const form=new FormData(e.currentTarget)
          const note=String(form.get('note'))
          if(row.state==='ready_for_review')save.mutate({action:'verify',target:row.order_id,details:{note}})
          else {
            const file=form.get('evidence')
            if(file instanceof File&&file.size)save.mutate({action:'receipt',target:row.order_id,file,details:{
              note,amount_paise:rupeesToPaise(form.get('amount')),reference:String(form.get('reference')),
              ...(row.channel==='upi'?{merchant_account:record.merchant_account}:{}),
            }})
          }
        }}>
          {row.state!=='ready_for_review'&&<>
            <label className="admin-field">Confirmed receipt (₹)<input name="amount" type="number" min=".01" step=".01" required/></label>
            <label className="admin-field">Bank or deposit reference<input name="reference" required minLength={4} maxLength={160}/></label>
            {row.channel==='upi'&&<p>Authorized merchant account {record.merchant_account??'unconfigured'}</p>}
            <label className="admin-field">Private finance evidence<input name="evidence" type="file" accept="application/pdf,image/jpeg,image/png,image/webp" required/></label>
          </>}
          <label className="admin-field">Finance review note<textarea name="note" required minLength={8} maxLength={400}/></label>
          <label className="admin-check"><input type="checkbox" required/>I checked the actual deposit or credit against finance records.</label>
          <button className="admin-button" disabled={save.isPending}>{row.state==='ready_for_review'?'Verify collection':'Record confirmed receipt'}</button>
        </form>}
      </details>)}
    </>}
  </section>
}

import {useState,type FormEvent} from 'react'
import {useMutation,useQuery,useQueryClient} from '@tanstack/react-query'
import {useSearchParams} from 'react-router-dom'
import {formatPrice} from '../../lib/format'
import {downloadAdminCsv} from '../../lib/adminTable'
import {logistics,rupeesToPaise,type Settlement,type PayableShipment} from '../../services/logistics'
import type {Json} from '../../types/database.types'
import {RiderFinance} from './RiderFinance'

const transitions:Record<string,string[]> = {pending:['under_review','disputed'],under_review:['approved','disputed'],disputed:['under_review']}
const display=(status:string)=>status.replaceAll('_',' ')
const approvedStatuses=new Set(['approved','partially_paid','paid'])
const paymentMethods=[['bank_transfer','Bank transfer'],['upi','UPI'],['cheque','Cheque'],['other','Other recorded method']]

export function LogisticsSettlements() {
  const [params]=useSearchParams()
  const [partner,setPartner]=useState(params.get('partner')??'')
  const [extraKind,setExtraKind]=useState('')
  const [period,setPeriod]=useState({from:'',to:''})
  const client=useQueryClient()
  const data=useQuery({queryKey:['admin','logistics-finance',partner],queryFn:()=>logistics.finance('read',{partner_id:partner||null})})
  const partners=useQuery({queryKey:['admin','logistics','finance-partners'],queryFn:()=>logistics.read({queue:'all',page:1})})
  const ready=useQuery({queryKey:['admin','logistics','settlement-candidates',partner,period],
    enabled:Boolean(partner&&period.from&&period.to),queryFn:()=>logistics.finance<PayableShipment[]>('eligible',{partner_id:partner,...period})})
  const save=useMutation({mutationFn:(input:{action:string;details:Json})=>logistics.finance(input.action,input.details),onSuccess:()=>{
    void client.invalidateQueries({queryKey:['admin','logistics-finance']})
    void client.invalidateQueries({queryKey:['admin','logistics','settlement-candidates']})
  }})
  const rows=data.data?.batches??[]
  const error=data.error??ready.error??partners.error??save.error
  function create(event:FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const form=new FormData(event.currentTarget)
    try {
      save.mutate({action:'create',details:{partner_id:partner,...period,cycle:String(form.get('cycle')),
        reference:String(form.get('reference')),note:String(form.get('note')),
        shipments:form.getAll('shipment').map(String),returns:form.getAll('return').map(String),
        ...(extraKind?{rider_extras:[{kind:extraKind,amount_paise:rupeesToPaise(form.get('adjustment'),true),note:String(form.get('extra_note'))}]}:
          {adjustment_paise:rupeesToPaise(form.get('adjustment'),true)})}})
    } catch(error) { if(error instanceof Error)event.currentTarget.querySelector('input[name="adjustment"]')?.setAttribute('aria-invalid','true') }
  }
  return <><RiderFinance/><section className="admin-panel">
    <h2>Partner settlement ledger</h2>
    {error&&<p className="admin-error" role="alert">{error.message}</p>}
    {save.isSuccess&&<p role="status">Settlement ledger updated.</p>}
    {data.isPending&&<p role="status">Loading settlements…</p>}
    <div className="admin-actions">
      <button type="button" className="admin-button" disabled={!rows.length} onClick={()=>downloadAdminCsv('partner-settlements.csv',
        ['Partner','Reference','Status','From','To','Proposed (paise)','Approved (paise)','Paid (paise)','Outstanding (paise)'],
        rows.map(row=>{
          const approved=approvedStatuses.has(row.status)
          return [row.partner,row.reference,row.status,row.period_from,row.period_to,approved?null:row.total_paise,
            approved?row.total_paise:null,approved?row.paid_paise:null,approved?row.total_paise-row.paid_paise:null]
        }))}>Download CSV</button>
      <button type="button" className="admin-button" onClick={()=>window.print()}>Print settlements</button>
    </div>
    <form className="admin-form admin-assignment-card" onSubmit={create}>
      <h3 className="full">Create settlement</h3>
      <label className="admin-field">Partner<select required value={partner} onChange={e=>setPartner(e.target.value)}>
        <option value="">Select partner</option>{partners.data?.partners.map(item=><option value={item.id} key={item.id}>{item.name}</option>)}
      </select></label>
      <label className="admin-field">Cycle<select name="cycle"><option value="daily">Daily</option><option value="weekly">Weekly</option><option value="monthly">Monthly</option></select></label>
      <label className="admin-field">From<input type="date" value={period.from} required onChange={e=>setPeriod({...period,from:e.target.value})}/></label>
      <label className="admin-field">To<input type="date" value={period.to} required onChange={e=>setPeriod({...period,to:e.target.value})}/></label>
      <label className="admin-field">Invoice or settlement reference<input name="reference" required minLength={2} maxLength={160}/></label>
      <label className="admin-field">Rider settlement entry<select value={extraKind} onChange={e=>setExtraKind(e.target.value)}>
        <option value="">Standard adjustment</option><option value="additional_charge">Additional charge</option>
        <option value="incentive">Incentive</option><option value="adjustment">Documented rider adjustment</option>
      </select></label>
      {extraKind&&<label className="admin-field">Rider entry note<input name="extra_note" required minLength={4} maxLength={400}/></label>}
      <label className="admin-field">Adjustment (₹)<input name="adjustment" type="number" step=".01" min="-21474836.47" max="21474836.47" required defaultValue="0"/></label>
      <label className="admin-field full">Reconciliation notes<textarea name="note" required minLength={4} maxLength={2000}/></label>
      {ready.isFetching&&<p role="status">Loading delivered parcels…</p>}
      {ready.data&&<fieldset className="full"><legend>Eligible parcels and completed reverse pickups</legend>
        {!ready.data.length&&<p>No unsettled eligible parcels for this partner and period.</p>}
        {ready.data.map(item=><div key={item.id}><label><input type="checkbox" name={item.kind==='return'?'return':'shipment'} value={item.id}/>
          {' '}{item.tracking_number??item.order_number} · {item.kind==='return'?'Reverse pickup':'Parcel'} · {formatPrice(item.amount_paise/100)}</label></div>)}
      </fieldset>}
      <button className="admin-button primary" disabled={save.isPending||!ready.data?.length}>Create settlement</button>
    </form>
    {data.isSuccess&&!rows.length&&<p>No settlements for this filter.</p>}
    {rows.map(row=><SettlementCard row={row} key={row.id} busy={save.isPending}
      send={(action,details)=>save.mutate({action,details})}/>)}
  </section></>
}

function SettlementCard({row,busy,send}:{row:Settlement;busy:boolean;send:(action:string,details:Json)=>void}) {
  const approved=approvedStatuses.has(row.status)
  return <details className="admin-assignment-card">
    <summary>{row.partner} · {row.reference} · {display(row.status)} · {approved?
      `${formatPrice((row.total_paise-row.paid_paise)/100)} outstanding`:'Awaiting approval'}</summary>
    <p>{row.period_from} – {row.period_to} · {row.cycle}</p>
    <p>{formatPrice(row.total_paise/100)} {approved?`approved · ${formatPrice(row.paid_paise/100)} paid`:'proposed'}</p>
    {!!row.rider_extras?.length&&<ul>{row.rider_extras.map((extra,index)=><li key={index}>
      {display(extra.kind)} · {formatPrice(extra.amount_paise/100)} · {extra.note}
    </li>)}</ul>}
    {!!row.payments?.length&&<ul>{row.payments.map(payment=><li key={payment.reference}>{payment.reference} · {formatPrice(payment.amount_paise/100)}</li>)}</ul>}
    <div className="admin-actions">{transitions[row.status]?.map(status=><button key={status} type="button" className="admin-button"
      disabled={busy} onClick={()=>{if(window.confirm(`Change settlement to ${display(status)}?`))send('status',{id:row.id,status})}}>{display(status)}</button>)}</div>
    {['approved','partially_paid'].includes(row.status)&&<form className="admin-form" onSubmit={event=>{
      event.preventDefault()
      const form=new FormData(event.currentTarget)
      if(window.confirm('Record this completed payment?'))send('payment',{id:row.id,amount_paise:rupeesToPaise(form.get('amount')),
        bank_reference:String(form.get('bank_reference')),method:String(form.get('method'))})
    }}>
      <label className="admin-field">Paid amount (₹)<input name="amount" type="number" min=".01" max="21474836.47" step=".01" required/></label>
      <label className="admin-field">Payment method<select name="method" required>
        {paymentMethods.map(([value,text])=><option key={value} value={value}>{text}</option>)}
      </select></label>
      <label className="admin-field">Payment reference<input name="bank_reference" required minLength={2} maxLength={160}/></label>
      <button className="admin-button primary" disabled={busy}>Record payment</button>
    </form>}
  </details>
}

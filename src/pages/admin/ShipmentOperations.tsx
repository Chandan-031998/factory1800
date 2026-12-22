import {useState,type FormEvent} from 'react'
import {useMutation,useQuery,useQueryClient} from '@tanstack/react-query'
import {useAuth} from '../../context/AuthContext'
import {storageService} from '../../services/storage'
import {logistics,rupeesToPaise} from '../../services/logistics'
import {downloadAdminCsv} from '../../lib/adminTable'
import type {Json} from '../../types/database.types'

const reasons={
  delay:'Delivery delayed',customer_unavailable:'Customer unavailable',incorrect_address:'Incorrect address',
  unreachable:'Customer unreachable',refused:'Customer refused delivery',failed_attempt:'Failed delivery attempt',
  damaged:'Damaged parcel',lost:'Lost parcel',partner_unavailable:'Partner unavailable',return_to_origin:'Return to origin',
}

export function ShipmentOperations({id,courier,tracking,order,address}:{id:string;courier:boolean;tracking:string|null;order:string;address:string}) {
  const {user}=useAuth()
  const client=useQueryClient()
  const [notice,setNotice]=useState('')
  const key=['admin','logistics-shipment',id]
  const record=useQuery({queryKey:key,queryFn:()=>logistics.shipment(id),retry:false})
  const update=useMutation({mutationFn:async({action,fields}:{action:string;fields:FormData})=>{
    const values=Object.fromEntries(fields.entries()) as Record<string,string>
    if(action==='evidence'){
      const file=fields.get('file')
      if(!(file instanceof File)||!file.size||!user)throw new Error('Choose an evidence file.')
      return logistics.evidence(id,values.kind,file,user.id)
    }
    let details:Json=values
    if(action==='booking')details={...values,charge_paise:rupeesToPaise(fields.get('customer_charge')),packaging_paise:rupeesToPaise(fields.get('packaging'))}
    if(action==='exception')details={...values,retry_on:values.retry_on||null}
    if(action==='schedule')details={pickup_at:new Date(values.pickup_at).toISOString()}
    if(action==='reconcile_cost')details={note:values.note,packaging_paise:rupeesToPaise(fields.get('packaging')),
      actual_partner_paise:values.actual_partner?rupeesToPaise(fields.get('actual_partner')):null,
      failed_delivery_paise:values.failed?rupeesToPaise(fields.get('failed')):null}
    return logistics.shipment(id,action,details)
  },onSuccess:async data=>{
    client.setQueryData(key,data);setNotice('Shipment record saved.')
    await client.invalidateQueries({queryKey:['admin','logistics']})
  }})
  const openEvidence=useMutation({mutationFn:(path:string)=>storageService.signedUrl('logistics-evidence',path),
    onSuccess:url=>setNotice(url)})
  const result=record.data
  const booking=result?.booking
  const error=record.error??update.error??openEvidence.error
  function send(event:FormEvent<HTMLFormElement>,action:string) {
    event.preventDefault()
    update.mutate({action,fields:new FormData(event.currentTarget)})
  }
  function printableLabel() {
    const sheet=window.open('','_blank')
    if(!sheet)return setNotice('Allow pop-ups to print the shipment label.')
    sheet.opener=null
    sheet.document.title='Factory1800 shipment label'
    for(const value of ['Factory1800',order,tracking??'Tracking pending',booking?.awb,address]){
      if(!value)continue
      const field=sheet.document.createElement('p')
      field.textContent=value
      sheet.document.body.append(field)
    }
    sheet.print()
  }
  return <details className="admin-assignment-card">
    <summary>Courier booking, evidence and exceptions</summary>
    {record.isPending&&<p role="status">Loading shipment records…</p>}
    {error&&<p role="alert" className="admin-error">{error.message}</p>}
    {notice.startsWith('http')?<a href={notice} target="_blank" rel="noreferrer">Download private evidence</a>:notice&&<p role="status">{notice}</p>}
    <div className="admin-actions">
      <button type="button" className="admin-button" onClick={printableLabel}>Print shipment label</button>
      <button type="button" className="admin-button" onClick={()=>downloadAdminCsv(`shipment-${order}.csv`,
        ['Order','Shipment ID','Tracking','Courier AWB','Address'],[[order,id,tracking,booking?.awb,address]])}>Download shipment</button>
    </div>
    {result&&!result.shipped&&<form className="admin-form" onSubmit={event=>send(event,'schedule')}>
      <h4 className="full">Schedule pickup</h4>
      {result.costs?.pickup_at&&<p>Scheduled {new Date(result.costs.pickup_at).toLocaleString('en-IN')}</p>}
      <label className="admin-field">Pickup time<input type="datetime-local" name="pickup_at" required/></label>
      <button className="admin-button" disabled={update.isPending}>Save pickup schedule</button>
    </form>}
    {result?.shipped&&<form className="admin-form" key={JSON.stringify(result.costs)} onSubmit={event=>send(event,'reconcile_cost')}>
      <h4 className="full">Reconcile logistics cost</h4>
      <label className="admin-field">Actual partner charge (₹)<input name="actual_partner" type="number" min="0" step=".01"
        defaultValue={result.costs?.actual_partner_paise!=null?result.costs.actual_partner_paise/100:''}/></label>
      <label className="admin-field">Packaging cost (₹)<input name="packaging" type="number" min="0" step=".01" required
        defaultValue={(result.costs?.packaging_paise??booking?.packaging_paise??0)/100}/></label>
      <label className="admin-field">Verified failed-delivery charge (₹)<input name="failed" type="number" min="0" step=".01"
        defaultValue={result.costs?.failed_delivery_paise!=null?result.costs.failed_delivery_paise/100:''}/></label>
      <label className="admin-field">Cost evidence reference<textarea name="note" required minLength={4} maxLength={2000} defaultValue={result.costs?.note??''}/></label>
      <button className="admin-button" disabled={update.isPending}>Save reconciled cost</button>
    </form>}
    {(courier||result?.courier||booking)&&<form className="admin-form" key={booking?.awb??'new-booking'} onSubmit={event=>send(event,'booking')}>
      <h4 className="full">Manual external courier booking</h4>
      <label className="admin-field">Booking date<input type="date" name="booked_on" required defaultValue={booking?.booked_on}/></label>
      <label className="admin-field">Expected delivery<input type="date" name="estimated" required defaultValue={booking?.estimated}/></label>
      <label className="admin-field">External AWB<input name="awb" required minLength={2} maxLength={160} defaultValue={booking?.awb}/></label>
      <label className="admin-field">Courier tracking URL<input name="tracking_url" type="url" maxLength={500} defaultValue={booking?.tracking_url??''}/></label>
      <label className="admin-field">Actual courier charge (₹)<input name="customer_charge" required type="number" min="0" step=".01" defaultValue={(booking?.actual_charge_paise??0)/100}/></label>
      <label className="admin-field">Packaging cost (₹)<input name="packaging" required type="number" min="0" step=".01" defaultValue={(booking?.packaging_paise??0)/100}/></label>
      <button className="admin-button primary" disabled={update.isPending}>Save courier booking</button>
    </form>}
    {booking?.cancelled_at&&<p role="status">Courier booking cancelled · {booking.cancellation_note}</p>}
    {booking&&!booking.cancelled_at&&!result?.shipped&&<details><summary>Record courier cancellation</summary>
      <form className="admin-form" onSubmit={event=>{
        event.preventDefault()
        if(window.confirm('Record confirmation that this courier booking was cancelled?'))send(event,'cancel_booking')
      }}>
        <label className="admin-field full">Courier cancellation evidence<textarea name="note" minLength={4} maxLength={1200} required/></label>
        <button className="admin-button" disabled={update.isPending}>Save courier cancellation</button>
      </form>
    </details>}
    <form className="admin-form" onSubmit={event=>send(event,'evidence')}>
      <h4 className="full">Private shipment evidence</h4>
      <label className="admin-field">Evidence type<select name="kind">
        <option value="courier_receipt">Courier receipt</option><option value="handover">Proof of handover</option>
        <option value="delivery">Proof of delivery</option><option value="exception">Exception evidence</option>
      </select></label>
      <label className="admin-field">Evidence file<input required name="file" type="file" accept="application/pdf,image/jpeg,image/png,image/webp"/></label>
      <button className="admin-button" disabled={update.isPending}>Upload evidence</button>
      <ul className="full">{result?.evidence.map(item=><li key={item.id}>
        <button type="button" className="admin-button" onClick={()=>openEvidence.mutate(item.object_path)}>{item.kind.replaceAll('_',' ')} · {new Date(item.created_at).toLocaleString('en-IN')}</button>
      </li>)}</ul>
    </form>
    <form className="admin-form" onSubmit={event=>send(event,'exception')}>
      <h4 className="full">Record delivery exception</h4>
      <label className="admin-field">Exception reason<select name="reason">{Object.entries(reasons).map(([code,label])=><option key={code} value={code}>{label}</option>)}</select></label>
      <label className="admin-field">Rescheduled delivery date<input name="retry_on" type="date"/></label>
      <label className="admin-field">Staff notes<textarea name="note" required minLength={4} maxLength={2000}/></label>
      <label className="admin-field">Customer-visible update<textarea name="customer_message" maxLength={240}/></label>
      <button className="admin-button" disabled={update.isPending}>Record exception</button>
    </form>
    {!!result?.exceptions.length&&<p>{result.exceptions.length} recorded exceptions</p>}
    {result?.exceptions.map(item=><div key={item.id} className="admin-assignment-card">
      <p><strong>{reasons[item.reason as keyof typeof reasons]}</strong> · {item.resolved_at?'Resolved':'Open'}</p>
      <p>{item.note}</p><p>Staff {item.actor} · {new Date(item.created_at).toLocaleString('en-IN')}{item.retry_on&&` · Reattempt ${item.retry_on}`}</p>
      {!item.resolved_at&&<form onSubmit={event=>send(event,'resolve')}>
        <input type="hidden" name="id" value={item.id}/>
        <button className="admin-button" disabled={update.isPending}>Resolve exception</button>
      </form>}
    </div>)}
  </details>
}

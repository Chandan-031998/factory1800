import { LogisticsDeliveryReview } from '../LogisticsDeliveryReview'
import { LogisticsReverseEvidence } from '../LogisticsReverseEvidence'
import { useRef, useState } from 'react'
import { useMutation, useQuery } from '@tanstack/react-query'
import { Link } from 'react-router-dom'
import { requireSupabase } from '../../../lib/supabase'
import { useAuth } from '../../../context/AuthContext'
import { useAdmin } from '../../../context/AdminContext'
import { hasAdminMfa } from '../../../lib/adminMfa'
import { newRequestId } from '../../../lib/requestId'
import { coreFulfilment } from '../../../services/coreFulfilment'
import { localDelivery } from '../../../services/localDelivery'
import { catalogVendors } from '../../../services/catalogVendors'
import { adminDataService, type AdminRow } from '../../../services/adminData'
import { VendorDialog, VendorTable } from './shared'

const next:Record<string,[string,string][]> = {
  requested:[['approved','Approve return'],['rejected','Reject return'],['cancelled','Cancel request']],
  approved:[['received','Confirm receipt and inspection'],['cancelled','Cancel request']],
  received:[['completed','Complete return'],['rejected','Reject after inspection']],
}

export function CatalogReturnDetail({entry,close,refresh}:{entry:AdminRow;close:()=>void;refresh:()=>void}) {
  const {session}=useAuth()
  const {isAdmin,can}=useAdmin()
  const finance=isAdmin&&hasAdminMfa(session)
  const orderId=String(entry.order_id??'')
  const orderMethod=useQuery({
    queryKey:['admin','return-payment-method',orderId],enabled:finance&&Boolean(orderId),retry:false,
    queryFn:async()=>{
      const {data,error}=await requireSupabase().from('orders').select('payment_method').eq('id',orderId).single()
      if(error)throw new Error(error.message)
      return data.payment_method
    },
  })
  const [mode,setMode]=useState('review')
  const [showPickup,setShowPickup]=useState(false)
  const [message,setMessage]=useState('')
  const [evidence,setEvidence]=useState<{url:string;file:string}>()
  const cases=useQuery({queryKey:['admin','catalog-return-cases',entry.id],queryFn:()=>catalogVendors.returnCases(entry.id),enabled:finance,retry:false})
  const platform=useQuery({queryKey:['admin','core-return',entry.id],queryFn:()=>coreFulfilment.returnCase(entry.id),retry:false})
  const warehouse=can('orders.manage')&&hasAdminMfa(session)
  const attempt=useRef<{key:string;id:string}|null>(null)
  const dispose=useMutation({
    mutationFn:({item,form}:{item:string;form:FormData})=>{
      const decision=String(form.get('disposition')),note=String(form.get('condition_note'))
      const key=JSON.stringify([item,decision,note])
      const previous=attempt.current
      const id=previous?.key===key?previous.id:newRequestId()
      attempt.current={key,id}
      return coreFulfilment.disposition(entry.id,item,id,decision,note)
    },
    onSuccess:()=>{attempt.current=null;void platform.refetch();setMessage('Return inspection and disposition recorded.')},
  })
  const update=useMutation({
    mutationFn:async (form:FormData)=>{
      if(mode==='refund') await catalogVendors.recordRefund(entry.id,Math.round(Number(form.get('amount'))*100),String(form.get('reference')))
      else await adminDataService.reviewReturn(entry.id,String(form.get('status')),String(form.get('note')))
    },
    onSuccess:()=>{
      setMessage(mode==='refund'?'Confirmed refund recorded.':'Return status saved.')
      refresh()
      if(finance) void cases.refetch()
    },
  })
  const deliveryPartners=useQuery({queryKey:['admin','local-return-partners',entry.id],
    queryFn:()=>localDelivery.returnOptions(entry.id),enabled:finance&&showPickup&&Boolean(platform.data?.length),retry:false})
  const pickup=useMutation({
    mutationFn:(form?:FormData)=>{
      if(!form)return catalogVendors.returnPickup(entry.id,'picked_up')
      const pickupAt=new Date(String(form.get('when'))).toISOString()
      const partner=String(form.get('partner')??'')
      if(partner)return localDelivery.scheduleReturn(entry.id,partner,String(form.get('tracking')??''),pickupAt)
      return catalogVendors.returnPickup(entry.id,'schedule',String(form.get('carrier')),String(form.get('tracking')),pickupAt)
    },
    onSuccess:()=>{setShowPickup(false);setMessage('Return logistics updated.');refresh()},
  })
  const sign=useMutation({
    mutationFn:async(path:string)=>{
      const {data,error}=await requireSupabase().storage.from('return-attachments').createSignedUrl(path,300)
      if(error)throw new Error(error.message)
      return {url:data.signedUrl,file:path.split('/').at(-1)??'Evidence'}
    },
    onSuccess:setEvidence,
  })
  const status=String(entry.status)
  const attachments=Array.isArray(entry.attachment_paths)?entry.attachment_paths.filter((item):item is string=>typeof item==='string'):[]
  const refundable=finance&&entry.request_type==='return'&&['received','completed'].includes(status)&&entry.refund_status!=='refunded'&&platform.isSuccess&&(!platform.data||status==='completed')
  const externalRefund=refundable&&orderMethod.isSuccess&&orderMethod.data!=='cashfree'
  const actions=next[status]?.filter(([value])=>!platform.data||
    ((value!=='received'&&value!=='completed')||warehouse)&&!(status==='received'&&value==='rejected'))
  return <VendorDialog title="Return details" close={close} busy={update.isPending} wide>
    <p><Link to={`/admin/orders/${orderId}`}>Customer order</Link> · {status}</p>
    <p>{String(entry.reason??'')}</p><p>{String(entry.details??'')}</p>
    {attachments.map((path,index)=><button className="admin-button" type="button" key={path}
      onClick={()=>sign.mutate(path)} disabled={sign.isPending}>Prepare attachment {index+1}</button>)}
    {evidence&&<p><a href={evidence.url} target="_blank" rel="noreferrer">Open {evidence.file}</a></p>}
    {(update.error||sign.error||cases.error||platform.error||dispose.error)&&<p className="admin-error" role="alert">{(update.error??sign.error??cases.error??platform.error??dispose.error)?.message}</p>}
    {message&&<p role="status">{message}</p>}
    {platform.data?.map(line=><section className="admin-assignment-card" key={line.id}>
      <h3>{line.product} × {line.quantity}</h3>
      {line.variant&&<p>{line.variant}</p>}
      {line.disposition&&<p>{line.disposition.replaceAll('_',' ')}</p>}
      {finance&&<p>Refund limit for this line · ₹{(line.refund_cap_paise/100).toLocaleString('en-IN')}</p>}
      {warehouse&&status==='received'&&!line.disposition&&<form className="admin-form" onSubmit={event=>{
        event.preventDefault()
        dispose.mutate({item:line.id,form:new FormData(event.currentTarget)})
      }}>
        <label className="admin-field">Disposition<select name="disposition">
          <option value="quarantine">Quarantine</option><option value="damaged">Damaged</option>
          <option value="ineligible">Not eligible for restocking or refund</option><option value="saleable">Saleable</option>
        </select></label>
        <label className="admin-field full">Inspection and quantity received<textarea name="condition_note" minLength={4} maxLength={2000} required/></label>
        <label className="admin-check full"><input type="checkbox" required/>I verified the condition of all {line.quantity} units.</label>
        <button className="admin-button" disabled={dispose.isPending}>Save inspection and disposition</button>
      </form>}
    </section>)}
    {Boolean(cases.data?.length)&&<VendorTable columns={['Vendor','Item','Status','Vendor response','Case']}>
      {cases.data?.map(item=><tr key={item.id}><td>{item.vendor}</td><td>{item.product}</td><td>{item.status.replaceAll('_',' ')}</td><td>{item.response??'—'}</td><td><Link to={`/admin/vendors/returns/${item.id}`}>Vendor case</Link></td></tr>)}
    </VendorTable>}
    {Boolean(entry.reverse_scheduled_at)&&<p>Reverse pickup · {new Date(String(entry.reverse_scheduled_at)).toLocaleString('en-IN')} · {String(entry.reverse_tracking_reference)}</p>}
    {Boolean(entry.reverse_picked_up_at)&&<p>Return collected · {new Date(String(entry.reverse_picked_up_at)).toLocaleString('en-IN')}</p>}
    {warehouse&&Boolean(entry.reverse_scheduled_at)&&<LogisticsDeliveryReview kind="reverse" target={entry.id} onSaved={refresh}/>}
    {finance&&Boolean(entry.reverse_scheduled_at)&&<LogisticsReverseEvidence id={entry.id}/>}
    {pickup.error&&<p className="admin-error" role="alert">{pickup.error.message}</p>}
    {finance&&status==='approved'&&!entry.reverse_picked_up_at&&<div className="admin-actions">
      <button type="button" className="admin-button" onClick={()=>setShowPickup(current=>!current)}>Arrange return pickup</button>
      {Boolean(entry.reverse_scheduled_at)&&<button type="button" className="admin-button" disabled={pickup.isPending} onClick={()=>pickup.mutate(undefined)}>Record collection</button>}
    </div>}
    {showPickup&&<form className="admin-form" onSubmit={event=>{event.preventDefault();pickup.mutate(new FormData(event.currentTarget))}}>
      {deliveryPartners.error&&<p role="alert">{deliveryPartners.error.message}</p>}
      {deliveryPartners.data?.length?<label className="admin-field">Delivery partner<select name="partner" required>
        <option value="">Select partner</option>{deliveryPartners.data.map(partner=><option key={partner.id} value={partner.id}>{partner.name}</option>)}
      </select></label>:<label className="admin-field">Pickup partner<input name="carrier" required maxLength={120}/></label>}
      <label className="admin-field">Tracking reference<input name="tracking" required={!deliveryPartners.data?.length} maxLength={160}/></label>
      <label className="admin-field">Pickup time<input name="when" type="datetime-local" required/></label>
      <button className="admin-button primary" disabled={pickup.isPending||deliveryPartners.isFetching}>Save return pickup</button>
    </form>}
    {refundable&&orderMethod.error&&<p role="alert">{orderMethod.error.message}</p>}
    {refundable&&orderMethod.data==='cashfree'&&<p><Link to="/admin/payments">Request a refund in Customer payments</Link> · Return ID <code>{entry.id}</code></p>}
    {externalRefund&&<button type="button" className="admin-button" onClick={()=>{setMode(current=>current==='refund'?'review':'refund');update.reset()}}>
      {mode==='refund'?'Review return':'Record confirmed refund'}
    </button>}
    {((mode==='refund'&&externalRefund)||(mode==='review'&&platform.isSuccess&&Boolean(actions?.length)))&&<form className="admin-form" onSubmit={event=>{event.preventDefault();update.mutate(new FormData(event.currentTarget))}}>
      {mode==='refund'?<>
        <label className="admin-field">Refund amount (₹)<input name="amount" required step=".01" min=".01" type="number"/></label>
        <label className="admin-field">Bank or provider refund reference<input name="reference" required minLength={4} maxLength={180}/></label>
        <label className="admin-check full"><input type="checkbox" required/>I verified that this refund was actually issued.</label>
      </>:<>
        <label className="admin-field full">Return action<select name="status" required defaultValue="">
          <option value="">Select action</option>{actions?.map(([value,label])=><option key={value} value={value}>{label}</option>)}</select></label>
        <label className="admin-field full">Internal inspection or decision note<textarea name="note" maxLength={2000} minLength={platform.data?3:undefined} required={Boolean(platform.data)}/></label>
      </>}
      <button className="admin-button primary" disabled={update.isPending}>Save</button>
    </form>}
    <button type="button" className="admin-button" onClick={close} disabled={update.isPending}>Close</button>
  </VendorDialog>
}

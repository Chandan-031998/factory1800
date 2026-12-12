import { useState, type FormEvent } from 'react'
import { useQuery } from '@tanstack/react-query'
import { useSearchParams } from 'react-router-dom'
import { AdminSection, ErrorText, Status } from '../studio-management/shared'
import { dateLabel, money, paise, rupees } from '../studio-management/format'
import { useTask } from '../studio-management/useTask'
import { readField } from '../studio-manufacturing/format'
import { commerceKey, studioCommerce, type CommerceDetail } from './api'
import './commerce.css'

type OrderProps = {id:string;data:CommerceDetail;refresh:()=>Promise<unknown>;admin?:boolean}

export function OrderCommerce({id,data,refresh,admin=false}:OrderProps) {
  const [search]=useSearchParams()
  const gateway=useQuery({queryKey:[...commerceKey,'gateway',id],queryFn:studioCommerce.gateway,enabled:!admin&&data.ready_to_pay&&data.balance_paise>0,retry:false})
  const {busy,error,run}=useTask()
  const advanceDue=Math.max((data.advance_paise??0)-data.advance_received_paise,0)
  const reference=data.order_reference??data.request_reference
  const eligibleReceipts=data.payments.filter(row=>row.kind!=='refund'&&row.provider!=='razorpay')
  const awaiting=['design_approved','awaiting_payment'].includes(data.status)
  const [operation,setOperation]=useState('payment')
  const [notice,setNotice]=useState('')
  function record(event:FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const form=event.currentTarget,fields=new FormData(form)
    void run(async()=>{
      setNotice('')
      await studioCommerce.payment(id,operation,paise(readField(fields,'amount')),readField(fields,'reference'),
        readField(fields,'original')||undefined,readField(fields,'remark')||undefined)
      form.reset();await refresh();setNotice('Transaction recorded.')
    })
  }
  return <>
    {data.quote_id&&<AdminSection title="Payments and documents">
      <dl className="studio-brief-fields">{([
        ['Final order amount',data.total_paise],['Tax included',data.tax_paise],['Required advance',data.advance_paise],
        ['Advance received',data.advance_received_paise],['Total received',data.collected_paise],['Refunded',data.refunded_paise],
        ['Remaining balance',data.balance_paise],
      ] as const).map(([name,value])=><div key={name}><dt>{name}</dt><dd>{money(value)}</dd></div>)}</dl>
      {!admin&&search.get('payment')==='returned'&&<p role="status">Payment records update after the gateway verifies the transaction.
        {' '}<button className="text-link" type="button" onClick={()=>void run(refresh)}>Refresh payments</button></p>}
      {!admin&&awaiting&&<details><summary>Invoice billing details</summary>
        <form className="studio-management-form" onSubmit={event=>{
          event.preventDefault()
          const fields=new FormData(event.currentTarget)
          void run(async()=>{
            await studioCommerce.billing(id,Object.fromEntries(['name','line1','city','state','pin'].map(key=>[key,readField(fields,key)])))
            await refresh();setNotice('Billing details saved.')
          })
        }}>
          <label>Billing name<input name="name" required maxLength={120} defaultValue={data.billing_address?.name}/></label>
          <label>Street address<input name="line1" required maxLength={300} defaultValue={data.billing_address?.line1}/></label>
          <div className="studio-management-fields">
            <label>City<input name="city" required maxLength={100} defaultValue={data.billing_address?.city}/></label>
            <label>State<input name="state" required maxLength={100} defaultValue={data.billing_address?.state}/></label>
            <label>Billing PIN<input name="pin" required inputMode="numeric" pattern="[1-9][0-9]{5}" defaultValue={data.billing_address?.pin}/></label>
          </div>
          <button className="admin-button" type="submit" disabled={busy}>Save billing details</button>
        </form></details>}
      {data.order_reference&&data.status!=='cancelled'&&<button type="button" className="admin-button" disabled={busy}
        onClick={()=>void run(()=>studioCommerce.document('invoice',id,reference))}>Download invoice</button>}
      {data.payments.length>0&&<ul className="studio-management-history">{data.payments.map(payment=><li key={payment.id}>
        <strong>{payment.kind.replaceAll('_',' ')} · {money(payment.amount_paise)}</strong> · {dateLabel(payment.recorded_at,true)}
        <br/><span>{payment.reference}</span>{' '}
        <button type="button" className="text-link" disabled={busy} onClick={()=>void run(()=>studioCommerce.document(
          payment.kind==='refund'?'refund':'receipt',payment.id,payment.id))}>
          {payment.kind==='refund'?'Download refund record':'Download receipt'}</button>
      </li>)}</ul>}
      {!admin&&data.ready_to_pay&&data.balance_paise>0&&<div className="studio-management-actions">
        {gateway.data ? data.open_checkout ? <button type="button" className="admin-button primary" disabled={busy}
          onClick={()=>void run(()=>studioCommerce.checkout(id,data.open_checkout!.intent))}>Resume payment · {money(data.open_checkout.amount_paise)}</button> : <>
          {advanceDue>0&&advanceDue<data.balance_paise&&<button type="button" className="admin-button" disabled={busy}
            onClick={()=>void run(()=>studioCommerce.checkout(id,'advance'))}>Pay advance · {money(advanceDue)}</button>}
          <button type="button" className="admin-button primary" disabled={busy}
            onClick={()=>void run(()=>studioCommerce.checkout(id,'full'))}>{data.collected_paise>0?'Pay balance':'Pay in full'} · {money(data.balance_paise)}</button>
        </> : <p>{gateway.isPending?'Checking online payment availability…':'Online payment is currently unavailable. Contact Studio support for payment options.'}</p>}
      </div>}
      {admin&&awaiting&&data.advance_paise===0&&<button type="button" className="admin-button primary" disabled={busy}
        onClick={()=>void run(async()=>{await studioCommerce.payment(id,'confirm_zero',0,'');await refresh()})}>Confirm order with no advance due</button>}
      {admin&&(data.ready_to_pay||eligibleReceipts.length>0)&&<form className="studio-management-form studio-decision" onSubmit={record}>
        <h3>Record verified external transaction</h3>
        {data.open_checkout&&<p>An online payment is open. Resolve it before entering an external transaction.</p>}
        <label>Transaction type<select value={operation} onChange={event=>setOperation(event.target.value)}>
          <option value="payment" disabled={!data.ready_to_pay||!data.balance_paise}>Customer payment</option>
          <option value="refund" disabled={!eligibleReceipts.length}>External refund</option></select></label>
        {operation==='refund'&&<label>Original payment<select name="original" required><option value="">Select payment</option>
          {eligibleReceipts.map(payment=><option key={payment.id} value={payment.id}>{payment.reference} · {money(payment.amount_paise)}</option>)}</select></label>}
        <div className="studio-management-fields"><label>Verified amount (₹)<input key={operation} name="amount" type="number" min=".01" step=".01" required
          defaultValue={operation==='payment'&&advanceDue>0?rupees(advanceDue):undefined}/></label>
          <label>Transaction reference<input name="reference" maxLength={160} required/></label></div>
        <label>Transaction note<textarea name="remark" maxLength={2000} required={operation==='refund'}/></label>
        <button type="submit" className="admin-button primary" disabled={busy||Boolean(data.open_checkout)||(operation==='payment'&&(!data.ready_to_pay||!data.balance_paise))}>Record transaction</button>
      </form>}
      {notice&&<p role="status">{notice}</p>}<ErrorText error={error}/>
    </AdminSection>}
    {!admin&&data.timeline.length>0&&<AdminSection title="Order timeline">
      <ol className="studio-customer-timeline">{data.timeline.map(step=><li key={step.step}><strong>{step.step}</strong>
        <time dateTime={step.at}>{dateLabel(step.at,true)}</time></li>)}</ol>
    </AdminSection>}
    <ServiceDesk id={id} data={data} admin={admin} refresh={refresh}/>
    {admin&&data.order_reference&&<Costs id={id} data={data} refresh={refresh}/>}
  </>
}

function ServiceDesk({id,data,admin,refresh}:OrderProps) {
  const {busy,error,run}=useTask()
  const awaitingCancellation=data.service.some(item=>item.kind==='cancellation'&&item.status==='pending')
  return <AdminSection title={admin?'Customer support and cancellation':'Custom Studio support'}>
    {!admin&&data.cancellation_policy&&<p className="studio-preserve-lines">{data.cancellation_policy}</p>}
    {!admin&&data.refund_policy&&<p className="studio-preserve-lines">{data.refund_policy}</p>}
    <ul className="studio-management-history">{data.service.map(item=><li key={item.id}>
      <strong>{item.kind==='support'?'Support request':'Cancellation request'}</strong> <Status value={item.status}/> · {dateLabel(item.created_at,true)}
      <p className="studio-preserve-lines">{item.body}</p>{item.response&&<p className="studio-preserve-lines">{item.response}</p>}
      {admin&&item.status==='pending'&&<form className="studio-management-form" onSubmit={event=>{
        event.preventDefault()
        const fields=new FormData(event.currentTarget)
        const submitter=(event.nativeEvent as SubmitEvent).submitter as HTMLButtonElement|null
        void run(async()=>{await studioCommerce.service(id,submitter?.value==='decline'?'decline':'resolve',readField(fields,'reply'),item.id);await refresh()})
      }}><label>Response<textarea name="reply" maxLength={4000} required/></label>
        <div className="studio-management-actions"><button type="submit" className="admin-button" value="resolve" disabled={busy}>
          {item.kind==='cancellation'?'Approve cancellation':'Resolve support request'}</button>
          <button type="submit" className="admin-button" value="decline" disabled={busy}>Decline</button></div>
      </form>}
    </li>)}</ul>
    {!admin&&<form className="studio-management-form" onSubmit={event=>{
      event.preventDefault()
      const form=event.currentTarget,fields=new FormData(form)
      void run(async()=>{await studioCommerce.service(id,readField(fields,'kind'),readField(fields,'body'));form.reset();await refresh()})
    }}><label>How can we help?<select name="kind"><option value="support">Request support</option>
      {data.can_cancel&&!awaitingCancellation&&<option value="cancellation">Request cancellation</option>}</select></label>
      <label>Details<textarea name="body" required maxLength={4000}/></label>
      <button type="submit" className="admin-button" disabled={busy}>Send request</button>
    </form>}
    <ErrorText error={error}/>
  </AdminSection>
}

function Costs({id,data,refresh}:OrderProps) {
  const {busy,error,run}=useTask()
  return <AdminSection title="Actual Factory1800 costs">
    <p>Enter only direct expenses paid by Factory1800 outside the vendor settlement. Use a negative amount to reverse an entry.</p>
    <ul className="studio-management-history">{data.costs?.map(cost=><li key={cost.id}>
      {cost.category} · {money(cost.amount_paise)} · {cost.reference} · {cost.note}</li>)}</ul>
    <form className="studio-management-form" onSubmit={event=>{
      event.preventDefault()
      const form=event.currentTarget,fields=new FormData(form)
      void run(async()=>{
        const input=readField(fields,'amount')
        const amount=input.startsWith('-')?-paise(input.slice(1)):paise(input)
        await studioCommerce.cost(id,readField(fields,'component'),amount,readField(fields,'reference'),readField(fields,'explanation'))
        form.reset();await refresh()
      })
    }}><div className="studio-management-fields">
      <label>Cost type<select name="component">{['manufacturing','materials','packaging','shipping','other'].map(kind=><option key={kind}>{kind}</option>)}</select></label>
      <label>Amount (₹)<input name="amount" type="number" step=".01" required/></label>
      <label>Cost reference<input name="reference" maxLength={160} required/></label></div>
      <label>Explanation<textarea name="explanation" maxLength={2000} required/></label>
      <button type="submit" className="admin-button" disabled={busy}>Record cost</button>
    </form><ErrorText error={error}/>
  </AdminSection>
}

import { newRequestId } from '../../../lib/requestId'
import { useRef, useState } from 'react'
import { useMutation, useQuery } from '@tanstack/react-query'
import { catalogVendors } from '../../../services/catalogVendors'
import { formatPrice } from '../../../lib/format'
import { VendorDialog, VendorLoading, VendorTable } from './shared'

const transitions: Record<string,[string,string][]> = {
  pending:[['processing','Start processing'],['disputed','Put on hold']],
  processing:[['completed','Record confirmed bank payment'],['failed','Record failed payment'],['disputed','Put on hold']],
  disputed:[['pending','Release hold']],
  failed:[['pending','Return to pending']],
}

export function CreateCatalogSettlement({vendorId,saved}:{vendorId:string;saved:(id:string)=>void}) {
  const mutation=useMutation({
    mutationFn:(form:FormData)=>catalogVendors.buildSettlement(vendorId,String(form.get('start')),String(form.get('end'))),
    onSuccess:id=>{if(id)saved(id)},
  })
  return <details className="admin-panel admin-vendor-panel">
    <summary>Create catalogue settlement</summary>
    <form className="admin-form" onSubmit={event=>{event.preventDefault();mutation.mutate(new FormData(event.currentTarget))}}>
      <label className="admin-field">Period start<input name="start" type="date" required/></label>
      <label className="admin-field">Period end<input name="end" type="date" required/></label>
      <button className="admin-button primary" disabled={mutation.isPending}>Generate eligible statement</button>
      {mutation.error&&<p className="admin-error full" role="alert">{mutation.error.message}</p>}
    </form>
  </details>
}

export function CatalogSettlement({id,close,refresh}:{id:string;close:()=>void;refresh:()=>void}) {
  const [next,setNext]=useState('')
  const adjustmentId=useRef<string>(null)
  const query=useQuery({queryKey:['admin','catalog-settlement',id],queryFn:()=>catalogVendors.statement(id),retry:false})
  const mutation=useMutation({
    mutationFn:(reference:string)=>catalogVendors.settlementStatus(id,next,reference||undefined),
    onSuccess:async ()=>{setNext('');await query.refetch();refresh()},
  })
  const adjustment=useMutation({
    mutationFn:(form:FormData)=>{
      adjustmentId.current??=newRequestId()
      return catalogVendors.settlementAdjustment(id,String(form.get('type')),Math.round(Number(form.get('amount'))*100),
        String(form.get('reason')),adjustmentId.current)
    },
    onSuccess:async()=>{adjustmentId.current=null;await query.refetch();refresh()},
  })
  const statement=query.data
  return <VendorDialog title="Settlement statement" close={close} busy={mutation.isPending||adjustment.isPending} wide>
    {query.isPending&&<VendorLoading/>}
    {(query.error||mutation.error||adjustment.error)&&<p className="admin-error" role="alert">{(query.error??mutation.error??adjustment.error)?.message}</p>}
    {statement===null&&<p>This settlement was created outside catalogue operations.</p>}
    {statement&&<>
      <p>{statement.status==='completed'?'Paid':statement.status} · Payable {formatPrice(statement.payable)}</p>
      {statement.payment_reference&&<p>Confirmed bank reference · {statement.payment_reference}</p>}
      <button className="admin-button" onClick={()=>{
        const csv=['Order or adjustment,Date,Amount (INR)',...statement.orders.map(line=>
          `${line.reference},${line.delivered_at},${line.amount}`)].join('\n')
        const url=URL.createObjectURL(new Blob([csv],{type:'text/csv'}))
        const link=document.createElement('a')
        link.href=url
        link.download=`settlement-${id}.csv`
        link.click()
        URL.revokeObjectURL(url)
      }}>Export statement</button>
      <VendorTable columns={['Order','Delivered','Agreed supply amount']}>
        {statement.orders.map(order=><tr key={order.id}><td>{order.reference}</td>
          <td>{new Date(order.delivered_at).toLocaleDateString('en-IN')}</td><td>{formatPrice(order.amount)}</td></tr>)}
      </VendorTable>
      {['pending','disputed'].includes(statement.status)&&<details>
        <summary>Record authorized adjustment</summary>
        <form className="admin-form" onSubmit={event=>{event.preventDefault();adjustment.mutate(new FormData(event.currentTarget))}}>
          <label className="admin-field">Type<select name="type"><option value="tax">Tax</option><option value="return_adjustment">Return adjustment</option>
            <option value="refund_adjustment">Refund adjustment</option></select></label>
          <label className="admin-field">Signed adjustment (₹)<input name="amount" type="number" step=".01" required/></label>
          <label className="admin-field full">Documented authorization or liability finding<textarea name="reason" minLength={5} maxLength={2000} required/></label>
          <button className="admin-button" disabled={adjustment.isPending||mutation.isPending}>Record adjustment</button>
        </form>
      </details>}
      {(transitions[statement.status]?.length??0)>0&&<form className="admin-form" onSubmit={event=>{
        event.preventDefault()
        mutation.mutate(String(new FormData(event.currentTarget).get('reference')??''))
      }}>
        <label className="admin-field full">Next action<select required value={next} onChange={event=>setNext(event.target.value)}>
          <option value="">Choose an action</option>{transitions[statement.status].map(([value,label])=><option key={value} value={value}>{label}</option>)}
        </select></label>
        {next==='completed'&&<><label className="admin-field full">Confirmed bank reference<input name="reference" required minLength={4} maxLength={180}/></label>
          <label className="admin-check full"><input type="checkbox" required/>I have verified that the payment was actually sent.</label></>}
        <button className="admin-button primary" disabled={!next||mutation.isPending}>Save settlement status</button>
      </form>}
    </>}
    <button type="button" className="admin-button" onClick={close} disabled={mutation.isPending}>Close</button>
  </VendorDialog>
}

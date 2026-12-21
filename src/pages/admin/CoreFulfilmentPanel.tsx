import { useRef, type FormEvent, type ReactNode } from 'react'
import { useMutation, useQueryClient } from '@tanstack/react-query'
import { useAuth } from '../../context/AuthContext'
import { useAdmin } from '../../context/AdminContext'
import { hasAdminMfa } from '../../lib/adminMfa'
import { newRequestId } from '../../lib/requestId'
import type { adminDataService } from '../../services/adminData'
import { coreFulfilment, fulfilmentLabel, type FulfilmentState, type ReconciliationHistory } from '../../services/coreFulfilment'
import type { Json } from '../../types/database.types'

type Detail = Awaited<ReturnType<typeof adminDataService.order>>
type Submit = (action:string,payload:Record<string,Json>)=>void

const shipmentTransitions:Record<string,string[]> = {
  created:['ready_for_handover'],
  ready_for_handover:['handed_over'],
  handed_over:['in_transit','out_for_delivery','delivered','delivery_exception'],
  in_transit:['out_for_delivery','delivered','delivery_exception'],
  out_for_delivery:['delivered','delivery_exception'],
  delivery_exception:['in_transit','out_for_delivery','delivered','returned_to_origin'],
}
const inspectionChecks = [
  ['product','Product matches'],['variant','Variant matches'],['quantity','Quantity matches'],
  ['condition','Condition acceptable'],['damage','No damage'],['colour','Colour matches'],['packaging','Ready to package'],
] as const

function value(form:FormData, name:string) {
  return String(form.get(name)??'').trim()
}

function ActionForm({action,label,busy,send,toPayload,children}:{
  action:string;label:string;busy:boolean;send:Submit;toPayload:(data:FormData)=>Record<string,Json>;children:ReactNode
}) {
  function submit(event:FormEvent<HTMLFormElement>) {
    event.preventDefault()
    send(action,toPayload(new FormData(event.currentTarget)))
  }
  return <form className="admin-form" onSubmit={submit}>
    {children}
    <button className="admin-button primary" disabled={busy}>{label}</button>
  </form>
}

export function CoreFulfilmentPanel({data,state}:{data:Detail;state:FulfilmentState|ReconciliationHistory|null}) {
  const client=useQueryClient()
  const {session}=useAuth()
  const {isAdmin}=useAdmin()
  const order=data.order
  const attempt=useRef<{key:string;operation:string}|null>(null)
  const save=useMutation({
    mutationFn:({action,payload}:{action:string;payload:Record<string,Json>})=>{
      const key=JSON.stringify({id:order.id,action,payload})
      const same=attempt.current
      const operation=same?.key===key?same.operation:newRequestId()
      attempt.current={key,operation}
      return coreFulfilment.operation(order.id,operation,action,payload)
    },
    onSuccess:async()=>{
      attempt.current=null
      await Promise.all([
        client.invalidateQueries({queryKey:['admin','orders']}),
        client.invalidateQueries({queryKey:['admin','order',order.id]}),
        client.invalidateQueries({queryKey:['admin','core-fulfilment',order.id]}),
        client.invalidateQueries({queryKey:['admin','core-fulfilment-stages']}),
      ])
    },
  })
  const send:Submit=(action,payload)=>save.mutate({action,payload})
  const busy=save.isPending
  const finance=isAdmin&&hasAdminMfa(session)
  const feedback=<>
    {save.error&&<p role="alert" className="admin-error">{save.error.message}</p>}
    {save.isSuccess&&<p role="status">Fulfilment record saved.</p>}
  </>
  if(!state||'historical' in state) return <details className="admin-assignment-card">
    <summary>Historical fulfilment reconciliation</summary>
    <ActionForm action="reconcile" label="Record reconciliation note" send={send} busy={busy} toPayload={form=>({note:value(form,'note')})}>
      <label className="admin-field full">Evidence reviewed or discrepancy<textarea name="note" required maxLength={2000}/></label>
    </ActionForm>
    {feedback}
    {state?.events.map(event=><p key={event.operation_id}>{new Date(event.occurred_at).toLocaleString('en-IN')} ·
      Staff {event.actor_id} · {String(event.details.note??'')}</p>)}
  </details>

  const hasHandover=state.lines.some(line=>line.dispatched>0)
  const hasPackages=state.packages.some(parcel=>!parcel.voided_at)
  const remaining=state.lines.reduce((count,line)=>count+line.active-line.dispatched,0)
  const itemName=(id:string)=>String(data.items.find(item=>item.id===id)?.product_name??id)
  return <section aria-label="Platform fulfilment">
    <h2>Platform fulfilment</h2>
    <dl className="admin-kv">
      <dt>Milestone</dt><dd>{fulfilmentLabel(state.stage)}</dd>
      <dt>Payment method</dt><dd>{order.payment_method==='cod'?'Cash on Delivery':String(order.payment_method)}</dd>
      <dt>Reserved units</dt><dd>{order.inventory_released_at?0:remaining}</dd>
    </dl>
    {feedback}
    {order.status==='confirmed'&&<button className="admin-button primary" disabled={busy} onClick={()=>send('start',{})}>Start preparation</button>}
    {state.lines.map(line=>{
      const item=data.items.find(entry=>entry.id===line.item_id)
      if(!item) return null
      if(!line.active) return <p key={line.item_id}>{String(item.product_name)} · Cancelled {line.cancelled} units</p>
      return <div className="admin-assignment-card" key={line.item_id}>
        <h3>{String(item.product_name)} × {line.active}</h3>
        <p>{String(item.variant_name??'')} · SKU {String(item.sku)}</p>
        <p>Picked {line.picked} · Inspection {fulfilmentLabel(line.qc)} · Packed {line.packed} · Shipped {line.dispatched}</p>
        {line.cancelled>0&&<p>Cancelled {line.cancelled} units</p>}
        {line.issue&&<p>Discrepancy · {line.issue}</p>}
        {order.status==='processing'&&line.packed===0&&<>
          <details>
            <summary>Record picked units</summary>
            <ActionForm action="pick" label="Save picking" busy={busy} send={send}
              toPayload={form=>({item_id:line.item_id,sku:value(form,'sku'),quantity:Number(value(form,'quantity')),
                issue:value(form,'issue')||null,note:value(form,'note')})}>
              <label className="admin-field">Verified SKU<input required name="sku"/></label>
              <label className="admin-field">Picked quantity<input name="quantity" type="number" min="0" max={line.active} defaultValue={line.picked} required/></label>
              <label className="admin-field">Discrepancy<select name="issue"><option value="">None</option><option value="missing">Missing</option><option value="damaged">Damaged</option></select></label>
              <label className="admin-field full">Picking notes<textarea name="note" maxLength={2000}/></label>
            </ActionForm>
          </details>
          {line.picked===line.active&&!line.issue&&<details>
            <summary>{line.qc==='pending'?'Record quality inspection':'Record reinspection'}</summary>
            <ActionForm action="inspect" label="Save inspection" busy={busy} send={send}
              toPayload={form=>({item_id:line.item_id,status:value(form,'status'),note:value(form,'note'),
                checks:{...Object.fromEntries(inspectionChecks.map(([id])=>[id,form.has(id)])),size:value(form,'size')}})}>
              {inspectionChecks.map(([id,label])=><label className="admin-check" key={id}><input type="checkbox" name={id}/>{label}</label>)}
              <label className="admin-field">Size<select name="size"><option value="not_applicable">Not applicable</option><option value="true">Matches</option><option value="false">Does not match</option></select></label>
              <label className="admin-field">Result<select name="status"><option value="passed">Passed</option><option value="failed">Failed</option><option value="reinspection_required">Reinspection required</option></select></label>
              <label className="admin-field full">Failure or corrective action notes<textarea name="note" maxLength={2000}/></label>
            </ActionForm>
          </details>}
        </>}
        {['confirmed','processing'].includes(order.status)&&!hasPackages&&order.payment_method==='cod'&&
          order.payment_status==='pending'&&state.lines.reduce((total,entry)=>total+entry.active,0)>1&&<details>
          <summary>Cancel units</summary>
          <ActionForm action="cancel_line" label="Cancel quantity" busy={busy} send={send} toPayload={form=>({item_id:line.item_id,quantity:Number(value(form,'quantity')),note:value(form,'note')})}>
            <label className="admin-field">Quantity<input name="quantity" type="number" min="1" max={Math.min(line.active,remaining-1)} defaultValue="1" required/></label>
            <label className="admin-field full">Cancellation reason<textarea name="note" minLength={3} maxLength={2000} required/></label>
          </ActionForm>
        </details>}
      </div>
    })}
    {state.stage==='ready_to_pack'&&<details className="admin-assignment-card">
      <summary>Create package</summary>
      <ActionForm action="pack" label="Save package" busy={busy} send={send} toPayload={form=>({
        package_type:value(form,'package_type'), grams:Number(value(form,'grams')),
        length_mm:Number(value(form,'length_mm')),width_mm:Number(value(form,'width_mm')),height_mm:Number(value(form,'height_mm')),
        note:value(form,'note'),items:Object.fromEntries(state.lines
          .map(line=>[line.item_id,Number(value(form,line.item_id))]).filter(([,quantity])=>Number(quantity)>0)),
      })}>
        {state.lines.filter(line=>line.active>line.packed).map(line=><label key={line.item_id} className="admin-field">
          {itemName(line.item_id)}<input key={line.packed} name={line.item_id} type="number" min="0" max={line.active-line.packed} defaultValue="0"/>
        </label>)}
        <label className="admin-field">Package type<input name="package_type" required maxLength={80}/></label>
        {([['grams','Weight (g)'],['length_mm','Length (mm)'],['width_mm','Width (mm)'],['height_mm','Height (mm)']] as const)
          .map(([id,label])=><label className="admin-field" key={id}>{label}<input name={id} type="number" min="1" required/></label>)}
        <label className="admin-field full">Packaging notes<textarea name="note" maxLength={2000}/></label>
      </ActionForm>
    </details>}
    {state.packages.map((parcel,index)=><section className="admin-assignment-card" key={parcel.id}>
      <h3>Package {index+1} · {parcel.package_type}</h3>
      <p>{parcel.id}</p><p>{parcel.grams} g · {parcel.length_mm} × {parcel.width_mm} × {parcel.height_mm} mm</p>
      <ul>{parcel.items.map(item=><li key={item.item_id}>{itemName(item.item_id)} × {item.quantity}</li>)}</ul>
      {!parcel.voided_at&&!hasHandover&&<details><summary>Void package for correction</summary>
        <ActionForm action="void_package" label="Void package" busy={busy} send={send}
          toPayload={form=>({package_id:parcel.id,note:value(form,'note')})}>
          <label className="admin-field full">Reason for repacking<textarea name="note" minLength={4} maxLength={2000} required/></label>
        </ActionForm>
      </details>}
      {parcel.voided_at?<p>Cancelled</p>:parcel.shipment?<ShipmentActions parcel={parcel} busy={busy} send={send} canHandover={order.status==='packed'}/>:
        <details><summary>Create manual shipment</summary>
          <ActionForm action="create_shipment" label="Save shipment" busy={busy} send={send} toPayload={form=>({
            package_id:parcel.id,courier:value(form,'courier'),tracking:value(form,'tracking'),url:value(form,'url'),
            pickup_location:value(form,'pickup_location'),estimated:value(form,'estimated'),note:value(form,'note'),
          })}>
            <label className="admin-field">Courier<input name="courier" maxLength={120} required/></label>
            <label className="admin-field">Tracking number<input name="tracking" maxLength={160} required/></label>
            <label className="admin-field">Tracking URL<input name="url" type="url" maxLength={500}/></label>
            <label className="admin-field">Pickup location<input name="pickup_location" maxLength={250} required/></label>
            <label className="admin-field">Expected delivery<input name="estimated" type="date"/></label>
            <label className="admin-field full">Shipment notes<textarea name="note" maxLength={2000}/></label>
          </ActionForm>
        </details>}
    </section>)}
    {finance&&order.payment_method==='cod'&&order.payment_status==='pending'&&['delivered','return_requested','returned'].includes(order.status)&&
      <details className="admin-assignment-card"><summary>Record COD collection</summary>
        <ActionForm action="cod" label="Record COD evidence" busy={busy} send={send} toPayload={form=>({
          collection:value(form,'collection'),amount_paise:Math.round(Number(value(form,'amount'))*100),
          collected_on:value(form,'collected_on'),reference:value(form,'reference'),note:value(form,'note'),
        })}>
          <label className="admin-field">Collection result<select name="collection">
            <option value="confirmed">Verified full receipt</option><option value="short">Short</option>
            <option value="missing">Missing</option><option value="disputed">Disputed</option>
          </select></label>
          <label className="admin-field">Collected amount (₹)<input name="amount" type="number" min="0" step=".01" required/></label>
          <label className="admin-field">Collection or review date<input name="collected_on" type="date" required/></label>
          <label className="admin-field">External payment reference<input name="reference" maxLength={180}/></label>
          <label className="admin-field full">Confirmation or exception evidence<textarea name="note" minLength={4} maxLength={2000} required/></label>
        </ActionForm>
      </details>}
    {!hasHandover&&['confirmed','processing','packed'].includes(order.status)&&order.payment_status==='pending'&&
      <details className="admin-assignment-card"><summary>Cancel order</summary>
        <ActionForm action="cancel" label="Confirm cancellation" busy={busy} send={send} toPayload={form=>({note:value(form,'note')})}>
          <label className="admin-field full">Cancellation reason<textarea name="note" minLength={3} maxLength={2000} required/></label>
        </ActionForm>
      </details>}
    {state.events.length>0&&<details className="admin-assignment-card">
      <summary>Fulfilment history</summary>
      {state.events.map(event=><details key={event.operation_id}>
        <summary>{event.action.replaceAll('_',' ')} · {new Date(event.occurred_at).toLocaleString('en-IN')}</summary>
        <p>{fulfilmentLabel(event.previous_state)} → {fulfilmentLabel(event.new_state)} · Staff {event.actor_id}</p>
        <p>Operation {event.operation_id}</p>
        {Object.keys(event.details).length>0&&<pre style={{whiteSpace:'pre-wrap',overflowWrap:'anywhere'}}>{JSON.stringify(event.details,null,2)}</pre>}
      </details>)}
    </details>}
  </section>
}

function ShipmentActions({parcel,busy,send,canHandover}:{
  parcel:FulfilmentState['packages'][number];busy:boolean;send:Submit;canHandover:boolean
}) {
  const shipment=parcel.shipment
  if(!shipment) return null
  const next=(shipmentTransitions[shipment.manual_status]??[]).filter(status=>status!=='handed_over'||canHandover)
  return <>
    <p>Staff-recorded shipment · {fulfilmentLabel(shipment.manual_status)}</p>
    <p>{shipment.id} · {shipment.provider} · {shipment.tracking_number}</p>
    {['created','ready_for_handover'].includes(shipment.manual_status)&&<details>
      <summary>Correct shipment details</summary>
      <ActionForm action="amend_shipment" label="Save shipment correction" busy={busy} send={send} toPayload={form=>({
        package_id:parcel.id,courier:value(form,'courier'),tracking:value(form,'tracking'),url:value(form,'url'),
        pickup_location:value(form,'pickup_location'),estimated:value(form,'estimated'),note:value(form,'note'),
      })}>
        <label className="admin-field">Courier<input name="courier" defaultValue={shipment.provider} maxLength={120} required/></label>
        <label className="admin-field">Tracking number<input name="tracking" defaultValue={shipment.tracking_number} maxLength={160} required/></label>
        <label className="admin-field">Tracking URL<input name="url" type="url" defaultValue={shipment.tracking_url??''} maxLength={500}/></label>
        <label className="admin-field">Pickup location<input name="pickup_location" maxLength={250} required/></label>
        <label className="admin-field">Expected delivery<input name="estimated" type="date" defaultValue={shipment.estimated_delivery_date??''}/></label>
        <label className="admin-field full">Reason for correction<textarea name="note" minLength={4} maxLength={2000} required/></label>
      </ActionForm>
    </details>}
    {next.length>0&&<ActionForm action="shipment_status" label="Record shipment update" busy={busy} send={send}
      toPayload={form=>({package_id:parcel.id,status:value(form,'status'),note:value(form,'note')})}>
      <label className="admin-field">Shipment status<select name="status" key={shipment.manual_status}>
        {next.map(status=><option key={status} value={status}>{status==='handed_over'?'Physical handover':fulfilmentLabel(status)}</option>)}
      </select></label>
      {next.includes('handed_over')&&<label className="admin-field">Actual handover time (optional)<input type="datetime-local" name="handover_at"/></label>}
      <label className="admin-field full">Handover evidence or exception notes<textarea name="note" key={shipment.manual_status} maxLength={2000}/></label>
    </ActionForm>}
  </>
}

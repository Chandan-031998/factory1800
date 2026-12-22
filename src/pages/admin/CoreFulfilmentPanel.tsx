import { PartnerAssignmentProgress } from './PartnerAssignmentProgress'
import { ShipmentOperations } from './ShipmentOperations'
import { useEffect, useRef, type FormEvent, type ReactNode } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useAuth } from '../../context/AuthContext'
import { useAdmin } from '../../context/AdminContext'
import { hasAdminMfa } from '../../lib/adminMfa'
import { newRequestId } from '../../lib/requestId'
import type { adminDataService } from '../../services/adminData'
import { coreFulfilment, fulfilmentLabel, type FulfilmentState, type ReconciliationHistory } from '../../services/coreFulfilment'
import { localDelivery, type DeliveryPartnerOption } from '../../services/localDelivery'
import { formatPrice } from '../../lib/format'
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

export function CoreFulfilmentPanel({data,state,selectedParcel}:{data:Detail;state:FulfilmentState|ReconciliationHistory|null;selectedParcel?:string|null}) {
  const client=useQueryClient()
  const {session}=useAuth()
  const {isAdmin}=useAdmin()
  const order=data.order
  const hasSelectedParcel=Boolean(selectedParcel&&state&&'packages' in state&&state.packages.some(parcel=>parcel.id===selectedParcel))
  useEffect(()=>{
    if(hasSelectedParcel)document.getElementById(`parcel-${selectedParcel}`)?.scrollIntoView({block:'start'})
  },[hasSelectedParcel,selectedParcel])
  const partners=useQuery({queryKey:['admin','delivery-partner-options',order.id],queryFn:()=>localDelivery.partners(order.id),
    enabled:state!=null&&'packages' in state&&state.packages.some(parcel=>!parcel.voided_at&&!parcel.historical_booking)
      &&order.status==='packed',retry:false})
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
        client.invalidateQueries({queryKey:['admin','logistics']}),
        client.invalidateQueries({queryKey:['admin','logistics-shipment']}),
        client.invalidateQueries({queryKey:['admin','partner-assignment-history']}),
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
    {state.packages.map((parcel,index)=><section className="admin-assignment-card" key={parcel.id} id={`parcel-${parcel.id}`} tabIndex={selectedParcel===parcel.id?0:undefined}>
      <h3>Package {index+1} · {parcel.package_type}</h3>
      <p>{parcel.id}</p><p>{parcel.grams} g · {parcel.length_mm} × {parcel.width_mm} × {parcel.height_mm} mm</p>
      <ul>{parcel.items.map(item=><li key={item.item_id}>{itemName(item.item_id)} × {item.quantity}</li>)}</ul>
      {!parcel.voided_at&&!parcel.historical_hold&&!hasHandover&&<details><summary>Void package for correction</summary>
        <ActionForm action="void_package" label="Void package" busy={busy} send={send}
          toPayload={form=>({package_id:parcel.id,note:value(form,'note')})}>
          <label className="admin-field full">Reason for repacking<textarea name="note" minLength={4} maxLength={2000} required/></label>
        </ActionForm>
      </details>}
      {parcel.historical_hold&&<p role="status">A historical booking is on hold. Review its evidence before replacement or cancellation.</p>}
      {parcel.voided_at?<p>Cancelled</p>:parcel.shipment?
        <ShipmentActions parcel={parcel} busy={busy} send={send} canHandover={order.status==='packed'}
          partners={partners.data??[]} partnerError={partners.error?.message}/>:
        order.status==='packed'&&<PartnerAssignment parcel={parcel} busy={busy} send={send} partners={partners.data??[]}
          partnerError={partners.error?.message}/>}
      {parcel.shipment&&parcel.local_delivery&&<PartnerAssignmentProgress shipment={parcel.shipment.id}/>}
      {parcel.shipment&&parcel.local_delivery&&!parcel.voided_at&&!parcel.historical_hold&&<ShipmentOperations
        id={parcel.shipment.id} courier={partners.data?.some(partner=>partner.id===parcel.local_delivery?.partner_id&&partner.kind==='courier')??false}
        tracking={parcel.shipment.tracking_number} order={order.order_number}
        address={Object.values(order.shipping_address as Record<string,unknown>).filter(Boolean).join(', ')}/>}
      {parcel.shipment?.manual_status==='returned_to_origin'&&<WarehouseReturnInspection packageId={parcel.id}
        items={parcel.items.map(item=>({id:item.item_id,name:itemName(item.item_id),quantity:item.quantity}))}/>}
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

function PartnerAssignment({parcel,busy,send,partners,partnerError}:{
  parcel:FulfilmentState['packages'][number];busy:boolean;send:Submit;partners:DeliveryPartnerOption[];partnerError?:string
}){
  const current=parcel.local_delivery
  const selectedIsEligible=partners.some(partner=>partner.id===current?.partner_id)
  return <details>
    <summary>{parcel.shipment?'Correct delivery partner or shipment':'Assign delivery partner'}</summary>
    {partnerError&&<p role="alert">{partnerError}</p>}
    {!partners.length&&<p>No active delivery partners cover this order’s city, state and PIN.</p>}
    {partners.length>0&&<ActionForm action="assign_delivery_partner" label="Save delivery partner" busy={busy} send={send} toPayload={form=>({
      package_id:parcel.id,partner_id:value(form,'partner'),partner_reference:value(form,'reference'),
      pickup_location:value(form,'pickup'),estimated:value(form,'estimated'),note:value(form,'note'),
      partner_instructions:value(form,'partner_instructions'),
      public_update:value(form,'public_update'),charge_paise:value(form,'charge')?Number(value(form,'charge')):null,
    })}>
      <label className="admin-field">Delivery partner<select name="partner" required defaultValue={selectedIsEligible?current?.partner_id:''}>
        <option value="">Select partner</option>
        {partners.map(partner=><option key={partner.id} value={partner.id}>{partner.name} · {partner.city} · {formatPrice(partner.charge_paise/100)} · {partner.days_min}–{partner.days_max} days</option>)}
      </select></label>
      <label className="admin-field">Partner tracking reference<input name="reference" maxLength={160} defaultValue={current?.partner_reference??''}/></label>
      <label className="admin-field">Pickup location<input name="pickup" minLength={2} maxLength={250} required defaultValue={partners[0]?.pickup_location??current?.pickup_location}/></label>
      <label className="admin-field">Actual partner charge (paise)<input name="charge" type="number" min="0" defaultValue={current?.charge_paise} placeholder="Use partner charge"/></label>
      <label className="admin-field">Estimated delivery date<input name="estimated" type="date" defaultValue={parcel.shipment?.estimated_delivery_date??''}/></label>
      <label className="admin-field full">Internal remarks<textarea name="note" maxLength={2000} minLength={parcel.shipment?4:undefined} required={Boolean(parcel.shipment)} defaultValue={current?.internal_remarks}/></label>
      <label className="admin-field full">Instructions for delivery partner<textarea name="partner_instructions" maxLength={1200}/></label>
      <label className="admin-field full">Customer-visible update<textarea name="public_update" maxLength={240} defaultValue={current?.public_update??''}/></label>
    </ActionForm>}
  </details>
}

function ShipmentActions({parcel,busy,send,canHandover,partners,partnerError}:{
  parcel:FulfilmentState['packages'][number];busy:boolean;send:Submit;canHandover:boolean;partners:DeliveryPartnerOption[];partnerError?:string
}) {
  const shipment=parcel.shipment
  if(!shipment)return null
  const local=parcel.local_delivery
  const displayed=shipment.manual_status==='cancelled'?shipment.manual_status:local?.milestone??shipment.manual_status
  const natural=shipmentTransitions[shipment.manual_status]??[]
  const options=local?natural.flatMap(status=>status==='delivery_exception'?['delivery_delayed','delivery_failed']:
    status==='returned_to_origin'?['returned_to_warehouse']:status):natural
  if(local&&shipment.manual_status==='delivery_exception')options.push(displayed==='delivery_delayed'?'delivery_failed':'delivery_delayed')
  const next=options.filter(status=>(status!=='handed_over'||canHandover)&&(!parcel.historical_booking||Boolean(shipment.shipped_at)))
  return <>
    <p>Staff-recorded tracking · {fulfilmentLabel(displayed)}</p>
    <p>{shipment.provider} · {shipment.tracking_number??'Tracking pending'}{local?.partner_reference&&` · Partner reference ${local.partner_reference}`}</p>
    {shipment.shipped_at&&<p>Dispatched {new Date(shipment.shipped_at).toLocaleString('en-IN')}</p>}
    {shipment.delivered_at&&<p>Delivered {new Date(shipment.delivered_at).toLocaleString('en-IN')}</p>}
    {local&&<p>{local.delivery_city} · {local.delivery_pin} · Partner charge {formatPrice(local.charge_paise/100)}</p>}
    {!parcel.historical_booking&&canHandover&&['created','ready_for_handover'].includes(shipment.manual_status)&&
      <PartnerAssignment parcel={parcel} busy={busy} send={send} partners={partners} partnerError={partnerError}/>}
    {next.length>0&&<ActionForm action="shipment_status" label="Record shipment update" busy={busy} send={send}
      toPayload={form=>({
        package_id:parcel.id,status:value(form,'status'),note:value(form,'note'),public_update:value(form,'public_update'),
        handover_at:value(form,'handover_at')?new Date(value(form,'handover_at')).toISOString():null,
      })}>
      <label className="admin-field">Shipment status<select name="status" key={displayed}>
        {next.map(status=><option value={status} key={status}>{fulfilmentLabel(status)}</option>)}
      </select></label>
      {next.includes('handed_over')&&<label className="admin-field">Physical handover date and time<input name="handover_at" type="datetime-local"/></label>}
      <label className="admin-field full">Handover, delivery or exception evidence<textarea name="note" key={displayed} maxLength={2000}/></label>
      {local&&<label className="admin-field full">Customer-visible update<textarea name="public_update" maxLength={240}/></label>}
    </ActionForm>}
  </>
}

function WarehouseReturnInspection({packageId,items}:{packageId:string;items:Array<{id:string;name:string;quantity:number}>}){
  const inspect=useMutation({mutationFn:({item,form}:{item:string;form:FormData})=>localDelivery.inspect(packageId,item,{
    ...Object.fromEntries(['saleable','damaged','quarantine','missing'].map(key=>[key,Number(form.get(key))])),
    received:form.has('received'),evidence:String(form.get('evidence')??''),
  })})
  return <details><summary>Inspect warehouse return</summary>
    {inspect.error&&<p role="alert">{inspect.error.message}</p>}
    {inspect.isSuccess&&<p role="status">Warehouse inspection recorded.</p>}
    {items.map(item=><form className="admin-form" key={item.id} onSubmit={event=>{
      event.preventDefault()
      inspect.mutate({item:item.id,form:new FormData(event.currentTarget)})
    }}>
      <h4 className="full">{item.name} × {item.quantity}</h4>
      {['saleable','damaged','quarantine','missing'].map(status=><label className="admin-field" key={status}>{status}
        <input name={status} type="number" min="0" max={item.quantity} defaultValue="0" required/>
      </label>)}
      <label className="admin-field full">Physical receipt and inspection evidence<textarea name="evidence" minLength={5} maxLength={1200} required/></label>
      <label className="admin-check full"><input name="received" required type="checkbox"/>I verified physical receipt and inspected these quantities.</label>
      <button className="admin-button" disabled={inspect.isPending}>Save warehouse inspection</button>
    </form>)}
  </details>
}

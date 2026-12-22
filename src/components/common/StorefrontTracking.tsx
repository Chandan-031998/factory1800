import { CheckCircle2, Circle } from 'lucide-react'
import { storefrontLink } from '../../lib/storefrontLink'
import { fulfilmentLabel } from '../../services/coreFulfilment'
import type { StorefrontTracking as Tracking } from '../../services/orders'

const steps=['confirmed','processing','packed','shipped','out_for_delivery','delivered']

function CourierLink({url}:{url:string|null}) {
  const href=storefrontLink(url,false)
  return href&&<a className="button button--outline" href={href} target="_blank" rel="noreferrer">Open courier tracking</a>
}

export function StorefrontTracking({tracking,status,paymentStatus}:{tracking:Tracking;status:string;paymentStatus?:string}) {
  const current=tracking.platform_stage??status
  const latestStep=steps.indexOf(status)
  const vendor=tracking.vendor_shipments?.filter((parcel,index,list)=>!parcel.tracking_number||
    list.findIndex(item=>item.tracking_number===parcel.tracking_number&&item.courier===parcel.courier)===index)
  return <>
    <p role="status">{fulfilmentLabel(current)}</p>
    {paymentStatus&&<p>Payment · {paymentStatus==='paid'?'Paid':paymentStatus.replaceAll('_',' ')}</p>}
    <div className="tracking-timeline">{steps.map((step,index)=>{
      const recorded=tracking.history.find(entry=>entry.to_status===step)?.created_at
      return <div key={step}>{recorded||index<=latestStep?<CheckCircle2/>:<Circle/>}
        <span><strong>{fulfilmentLabel(step)}</strong>{recorded&&<small>{new Date(recorded).toLocaleString('en-IN')}</small>}</span>
      </div>
    })}</div>
    {vendor?.map(parcel=><div key={parcel.id} className="tracking-shipment">
      <h3>Shipment · {fulfilmentLabel(parcel.status)}</h3>
      <p>{parcel.courier??'Courier pending'} · {parcel.tracking_number??'Tracking pending'}</p>
      {parcel.expected_delivery_at&&<p>Estimated delivery {new Date(parcel.expected_delivery_at).toLocaleDateString('en-IN')}</p>}
      <CourierLink url={parcel.tracking_url}/>
    </div>)}
    {!!tracking.platform_packages?.length&&<p>Factory1800 staff and delivery partners record these parcel updates.</p>}
    {tracking.platform_packages?.map((parcel,index)=><div key={parcel.id} className="tracking-shipment">
      <h3>Package {index+1} · {fulfilmentLabel(parcel.status)}</h3>
      <p>{parcel.latest_update_source==='partner'?'Partner-recorded tracking':'Staff-recorded tracking'} · {parcel.courier??'Delivery partner pending'} · {parcel.tracking_number??'Tracking pending'}</p>
      {parcel.external_awb?<p>Courier AWB {parcel.external_awb}</p>:parcel.partner_reference&&<p>Partner reference {parcel.partner_reference}</p>}
      {!!parcel.timeline?.length&&<details><summary>Parcel timeline</summary><ol>
        {parcel.timeline.map((event,index)=><li key={`${event.recorded_at}-${index}`}>{fulfilmentLabel(event.status)} · {event.source==='partner'?'Delivery partner':'Factory1800 staff'} ·
          {' '}{new Date(event.recorded_at).toLocaleString('en-IN')}{event.message&&<p>{event.message}</p>}</li>)}
      </ol></details>}
      {parcel.latest_update&&<p>{parcel.latest_update}</p>}
      {parcel.updated_at&&<p>Last update {new Date(parcel.updated_at).toLocaleString('en-IN')}</p>}
      {parcel.delivered_at&&<p>Delivered {new Date(parcel.delivered_at).toLocaleDateString('en-IN')}</p>}
      <ul>{parcel.items.map((item,itemIndex)=><li key={itemIndex}>{item.product}{item.variant&&` · ${item.variant}`} × {item.quantity}</li>)}</ul>
      {parcel.estimated&&<p>Estimated delivery {new Date(parcel.estimated).toLocaleDateString('en-IN')}</p>}
      <CourierLink url={parcel.tracking_url}/>
    </div>)}
    {tracking.return_tracking?.map((entry,index)=><section key={`${entry.reference??'return'}-${index}`} className="tracking-shipment">
      <h3>Return tracking</h3>
      <p>{entry.reference} · {fulfilmentLabel(entry.status)}</p>
      {!!entry.updates.length&&<ol>{entry.updates.map(update=><li key={update.at}>
        {update.message} · {new Date(update.at).toLocaleString('en-IN')}
      </li>)}</ol>}
    </section>)}
    {tracking.shipments.map(shipment=><div className="tracking-shipment" key={shipment.id}>
      <h3>Shipment</h3><p>{fulfilmentLabel(shipment.status)} · {shipment.provider??'Courier pending'} · {shipment.tracking_number??'Tracking pending'}</p>
      {shipment.estimated_delivery_date&&<p>Estimated delivery {new Date(shipment.estimated_delivery_date).toLocaleDateString('en-IN')}</p>}
      <CourierLink url={shipment.tracking_url}/>
    </div>)}
  </>
}

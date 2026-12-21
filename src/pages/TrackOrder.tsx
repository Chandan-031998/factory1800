import { OrderSeller } from '../features/business/Identity'
import { useBusiness } from '../features/business/settings'
import { useState } from 'react'
import { Search, CheckCircle2, Circle } from 'lucide-react'
import { useMutation } from '@tanstack/react-query'
import { useSearchParams } from 'react-router-dom'
import { usePageMeta } from '../hooks/usePageMeta'
import { fulfilmentLabel } from '../services/coreFulfilment'
import { orderService } from '../services/orders'
import { studioCommerce } from '../features/studio-commerce/api'
import { manufacturing } from '../features/studio-manufacturing/api'
import { ShipmentTracking } from '../features/studio-manufacturing/ProductionDesk'
import { stageName } from '../features/studio-manufacturing/format'
import { dateLabel } from '../features/studio-management/format'

const steps = ['confirmed','processing','packed','shipped','out_for_delivery','delivered']

async function findOrder(number: string) {
  const reference = number.trim().toUpperCase()
  if (/^F18-CO-\d{6,}$/.test(reference)) {
    const id=await studioCommerce.lookup(reference)
    if (!id) throw new Error('Custom order unavailable for this account.')
    return { kind:'custom' as const, reference, shipping:await manufacturing.shipping(id) }
  }
  if (/^F18-CUS-\d{6,}$/.test(reference)) {
    return { kind: 'custom' as const, reference, shipping: await manufacturing.track(reference) }
  }
  return { kind: 'catalogue' as const, data: await orderService.track(number) }
}

export default function TrackOrder() {
  const { identity } = useBusiness()
  usePageMeta('Track Order','Track the current status of your FACT18 order.')
  const [search] = useSearchParams()
  const [number, setNumber] = useState(search.get('number') ?? '')
  const track = useMutation({ mutationFn: findOrder })
  const order = track.data?.kind === 'catalogue' ? track.data.data : null
  const custom = track.data?.kind === 'custom' ? track.data : null
  const position = steps.indexOf(String(order?.order.status ?? ''))
  const shipment = order?.shipments[0]
  const parcels = order?.vendor_shipments?.filter((parcel,index,list)=>!parcel.tracking_number ||
    list.findIndex(item=>item.tracking_number===parcel.tracking_number&&item.courier===parcel.courier)===index)
  return <div className="page-shell track-page">
    <header className="simple-page-header"><span>Your order</span><h1>Track your order</h1><p>Only orders belonging to your signed-in account can be viewed.</p></header>
    <form onSubmit={event => { event.preventDefault(); track.mutate(number) }}>
      <label>Order number<input value={number} onChange={event => setNumber(event.target.value)} placeholder="F18-20261206-100001 or F18-CO-000001" required/></label>
      <button className="button button--primary" disabled={track.isPending}><Search/>{track.isPending?'Checking…':'Track order'}</button>
      {track.error && <p role="alert">{track.error.message}</p>}
    </form>
    {custom && <section className="demo-panel">
      <h2>{custom.reference}</h2>
      {custom.shipping?.stage ? <>
        <p>{stageName(custom.shipping.stage)}{custom.shipping.planned_delivery_date && <> · Expected {dateLabel(custom.shipping.planned_delivery_date)}</>}</p>
        {custom.shipping.shipment && <ShipmentTracking shipment={custom.shipping.shipment}/>}
      </> : <p>Production and delivery updates will appear here once your custom order is confirmed.</p>}
    </section>}
    {order && <section className="demo-panel">
      <h2>{String(order.order.order_number)}</h2><OrderSeller orderId={order.order.id} identity={identity}/><p>Payment: {String(order.order.payment_status).replaceAll('_',' ')}</p>
      {order.platform_stage&&<p role="status">{fulfilmentLabel(order.platform_stage)}</p>}
      <div className="tracking-timeline">{steps.map((step,index) => {
        const createdAt = order.history.find(entry => entry.to_status === step)?.created_at
        return <div key={step}>{index <= position ? <CheckCircle2/> : <Circle/>}
          <span><strong>{step.replaceAll('_',' ')}</strong>{Boolean(createdAt) && <small>{new Date(String(createdAt)).toLocaleString('en-IN')}</small>}</span>
        </div>
      })}</div>
      {parcels?.map(shipping=><div key={shipping.id} className="tracking-shipment">
        <h3>Shipment · {shipping.status.replaceAll('_',' ')}</h3>
        <p>{shipping.courier??'Courier pending'} · {shipping.tracking_number??'Tracking pending'}</p>
        {shipping.expected_delivery_at&&<p>Estimated delivery {new Date(shipping.expected_delivery_at).toLocaleDateString('en-IN')}</p>}
        {shipping.tracking_url?.startsWith('https://')&&<a className="button button--outline" href={shipping.tracking_url} target="_blank" rel="noreferrer">Open courier tracking</a>}
      </div>)}
      {order.platform_packages?.map((parcel,index)=><div key={parcel.id} className="tracking-shipment">
        <h3>Package {index+1} · {fulfilmentLabel(parcel.status)}</h3>
        <p>Staff-recorded tracking · {parcel.courier} · {parcel.tracking_number}</p>
        <ul>{parcel.items.map((item,itemIndex)=><li key={itemIndex}>{item.product}{item.variant&&` · ${item.variant}`} × {item.quantity}</li>)}</ul>
        {parcel.estimated&&<p>Estimated delivery {new Date(parcel.estimated).toLocaleDateString('en-IN')}</p>}
        {parcel.tracking_url?.startsWith('https://')&&<a className="button button--outline" href={parcel.tracking_url} target="_blank" rel="noreferrer">Open courier tracking</a>}
      </div>)}
      {shipment && <div>
        <h3>Shipment</h3><p>{String(shipment.provider ?? 'Courier pending')} · {String(shipment.tracking_number ?? 'Tracking pending')}</p>
        {Boolean(shipment.estimated_delivery_date) && <p>Estimated delivery: {new Date(String(shipment.estimated_delivery_date)).toLocaleDateString('en-IN')}</p>}
        {Boolean(shipment.tracking_url) && <a className="button button--outline" href={String(shipment.tracking_url)} target="_blank" rel="noreferrer">Open courier tracking</a>}
      </div>}
    </section>}
  </div>
}

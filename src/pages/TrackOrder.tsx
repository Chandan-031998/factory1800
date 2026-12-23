import { OrderSeller } from '../features/business/Identity'
import { useBusiness } from '../features/business/settings'
import { useState } from 'react'
import { Search } from 'lucide-react'
import { useMutation, useQuery } from '@tanstack/react-query'
import { useSearchParams } from 'react-router-dom'
import { usePageMeta } from '../hooks/usePageMeta'
import { StorefrontTracking } from '../components/common/StorefrontTracking'
import { useAuth } from '../context/AuthContext'
import { formatDeliveryWindow } from '../services/sameDay'
import { refreshStorefrontTracking, orderService } from '../services/orders'
import { studioCommerce } from '../features/studio-commerce/api'
import { manufacturing } from '../features/studio-manufacturing/api'
import { ShipmentTracking } from '../features/studio-manufacturing/ProductionDesk'
import { stageName } from '../features/studio-manufacturing/format'
import { dateLabel } from '../features/studio-management/format'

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
  const {user}=useAuth()
  const track = useMutation({ mutationFn: ({reference}:{reference:string;owner:string})=>findOrder(reference) })
  const result=track.variables?.owner===user?.id?track.data:null
  const catalogue=result?.kind==='catalogue'?result.data:null
  const reference=catalogue?.order.order_number
  const updates=useQuery({queryKey:['tracked-order',user?.id,reference],queryFn:()=>orderService.track(reference!),
    enabled:Boolean(user&&reference),initialData:catalogue??undefined,initialDataUpdatedAt:track.submittedAt,
    staleTime:20_000,refetchInterval:query=>query.state.data?refreshStorefrontTracking(query.state.data.order.status,query.state.data):false})
  const order=catalogue&&!updates.error?(updates.data??catalogue):null
  const custom = result?.kind === 'custom' ? result : null
  return <div className="page-shell track-page">
    <header className="simple-page-header"><span>Your order</span><h1>Track your order</h1><p>Only orders belonging to your signed-in account can be viewed.</p></header>
    <form onSubmit={event => { event.preventDefault(); if(user)track.mutate({reference:number,owner:user.id}) }}>
      <label>Order number<input value={number} onChange={event => setNumber(event.target.value)} placeholder="F18-20261206-100001 or F18-CO-000001" required/></label>
      <button className="button button--primary" disabled={track.isPending}><Search/>{track.isPending?'Checking…':'Track order'}</button>
      {(track.error??updates.error) && <p role="alert">{(track.error??updates.error)?.message}</p>}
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
      {order.delivery_promise&&<p>Promised delivery · {formatDeliveryWindow(order.delivery_promise)}</p>}
      <StorefrontTracking tracking={order} status={order.order.status}/>
    </section>}
  </div>
}

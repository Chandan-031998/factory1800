import { useState } from 'react'
import { Search, CheckCircle2, Circle } from 'lucide-react'
import { useMutation } from '@tanstack/react-query'
import { usePageMeta } from '../hooks/usePageMeta'
import { orderService } from '../services/orders'

const steps=['confirmed','processing','packed','shipped','out_for_delivery','delivered']
export default function TrackOrder(){
  usePageMeta('Track Order','Track the current status of your FACT18 order.')
  const[number,setNumber]=useState(''),track=useMutation({mutationFn:orderService.track})
  const current=String(track.data?.order.status??''),position=steps.indexOf(current),shipment=track.data?.shipments[0]
  return <div className="page-shell track-page"><header className="simple-page-header"><span>Your order</span><h1>Track your order</h1><p>Only orders belonging to your signed-in account can be viewed.</p></header><form onSubmit={(event)=>{event.preventDefault();track.mutate(number)}}><label>Order number<input value={number} onChange={(event)=>setNumber(event.target.value)} placeholder="F18-20261206-100001" required/></label><button className="button button--primary" disabled={track.isPending}><Search/>{track.isPending?'Checking…':'Track order'}</button>{track.error&&<p role="alert">{track.error.message}</p>}</form>{track.data&&<section className="demo-panel"><h2>{String(track.data.order.order_number)}</h2><p>Payment: {String(track.data.order.payment_status).replaceAll('_',' ')}</p><div className="tracking-timeline">{steps.map((step,index)=><div key={step}>{index<=position?<CheckCircle2/>:<Circle/>}<span><strong>{step.replaceAll('_',' ')}</strong>{Boolean(track.data!.history.find((entry)=>entry.to_status===step)?.created_at)&&<small>{new Date(String(track.data!.history.find((entry)=>entry.to_status===step)!.created_at)).toLocaleString('en-IN')}</small>}</span></div>)}</div>{shipment&&<div><h3>Shipment</h3><p>{String(shipment.provider??'Courier pending')} · {String(shipment.tracking_number??'Tracking pending')}</p>{Boolean(shipment.estimated_delivery_date)&&<p>Estimated delivery: {new Date(String(shipment.estimated_delivery_date)).toLocaleDateString('en-IN')}</p>}{Boolean(shipment.tracking_url)&&<a className="button button--outline" href={String(shipment.tracking_url)} target="_blank" rel="noreferrer">Open courier tracking</a>}</div>}</section>}</div>
}

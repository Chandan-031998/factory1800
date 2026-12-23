import { Link, useParams } from 'react-router-dom'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { StorefrontTracking } from '../components/common/StorefrontTracking'
import { DeliveryCodes } from '../components/common/DeliveryCode'
import { useAuth } from '../context/AuthContext'
import { formatDeliveryWindow } from '../services/sameDay'
import { studioCommerce } from '../features/studio-commerce/api'
import { usePageMeta } from '../hooks/usePageMeta'
import { formatPrice } from '../lib/format'
import { cashfree } from '../services/cashfree'
import { refreshStorefrontTracking, orderService } from '../services/orders'
import { productService } from '../services/product'
import '../styles/account.css'

export default function CustomerOrderDetail() {
  const {id=''}=useParams()
  const {user}=useAuth()
  const client=useQueryClient()
  const key=['customer-order',user?.id,id]
  const order=useQuery({queryKey:key,queryFn:()=>orderService.detail(id),enabled:Boolean(user&&id),retry:false,
    refetchInterval:query=>query.state.data?refreshStorefrontTracking(query.state.data.status,query.state.data.tracking):false})
  const online=useQuery({queryKey:['cashfree-order',user?.id,id],queryFn:()=>cashfree.status(id),
    enabled:order.data?.payment_method==='cashfree',retry:false})
  const cancel=useMutation({mutationFn:()=>orderService.cancel(id),onSuccess:async()=>{
    await Promise.all([client.invalidateQueries({queryKey:key}),client.invalidateQueries({queryKey:['orders']}),
      client.invalidateQueries({queryKey:['core-order-progress']})])
  }})
  const invoice=useMutation({mutationFn:()=>orderService.invoice(id),onSuccess:url=>window.open(url,'_blank','noopener')})
  const document=useMutation({mutationFn:(kind:'storefront-receipt'|'storefront-refund')=>
    studioCommerce.document(kind,id,order.data?.number??id)})
  usePageMeta('Order details','View your Factory1800 order.',{noindex:true})
  const data=order.data
  const refunded=['refunded','partially_refunded'].includes(data?.payment_status??'')
  const paid=data?.payment_status==='paid'||refunded
  const amounts=data&&[
    ['Subtotal',data.subtotal_paise],['Discount',-data.discount_paise],['Shipping',data.shipping_paise],
    ['Tax',data.tax_paise],['Total',data.total_paise],
  ] as const
  return <div className="page-shell account-page">
    <header className="simple-page-header">
      <Link to="/account?tab=orders">Back to orders</Link><h1>{data?.number??'Order details'}</h1>
      {data&&<p>{new Date(data.created_at).toLocaleString('en-IN')}</p>}
      {data?.tracking.delivery_promise&&<p>Promised delivery · {formatDeliveryWindow(data.tracking.delivery_promise)}</p>}
    </header>
    {order.isPending&&<p role="status">Loading order…</p>}
    {order.error&&<p role="alert">{order.error.message}</p>}
    {data&&<>
      <section className="demo-panel"><h2>Items</h2>
        <div className="account-list">{data.items.map(item=><article key={item.id}>
          <div className="account-item-heading">
            <div><strong>{item.name}</strong><p>{[item.variant,item.sku].filter(Boolean).join(' · ')}</p></div>
            <b>{formatPrice(item.unit_price_paise/100)} per unit</b>
          </div>
          {item.image_path&&<img width="88" height="110" loading="lazy" src={productService.publicImageUrl(item.image_path)} alt={item.name}/>}
          <p>Ordered {item.original_quantity} · Active {item.active_quantity} · Cancelled {item.original_quantity-item.active_quantity}</p>
          <p>Original line total {formatPrice(item.line_total_paise/100)}
            {item.discount_paise>0&&` · Discount ${formatPrice(item.discount_paise/100)}`}</p>
        </article>)}</div>
      </section>
      <section className="demo-panel"><h2>Order total</h2>
        <dl>{amounts&&amounts.map(([label,amount])=><div key={label}><dt>{label}</dt><dd>{formatPrice(amount/100)}</dd></div>)}</dl>
        <p>{data.payment_method==='cod'?'Cash on Delivery':data.payment_method==='cashfree'?'Cashfree online payment':data.payment_method} · {data.payment_status.replaceAll('_',' ')}</p>
        {online.data&&<>
          {online.data.paid_paise!=null&&<p>Verified amount · {formatPrice(online.data.paid_paise/100)}</p>}
          {online.data.payment_reference&&<p>Reference {online.data.payment_reference}</p>}
          {online.data.refunds?.map((refund,index)=><p key={index}>Refund {refund.state==='succeeded'?'completed':refund.state} · {formatPrice(refund.amount_paise/100)}</p>)}
          {online.data.state==='pending'&&<Link to={`/payment/return?id=${id}`}>Check or retry online payment</Link>}
        </>}
      </section>
      <section className="demo-panel"><h2>Delivery address</h2>
        <p>{data.shipping_address.recipient_name}</p>
        <p>{[data.shipping_address.line1,data.shipping_address.line2,data.shipping_address.city,data.shipping_address.state,
          data.shipping_address.postal_code,data.shipping_address.country_code].filter(Boolean).join(', ')}</p>
      </section>
      <section className="demo-panel"><h2>Delivery progress</h2><StorefrontTracking tracking={data.tracking} status={data.status} paymentStatus={data.payment_status}/></section>
      {user&&data.tracking.platform_packages?.some(parcel=>parcel.status==='out_for_delivery')&&
        <DeliveryCodes key={`${user.id}:${id}`} order={id} customer={user.id}/>}
      <div className="account-item-actions">
        {data.can_cancel&&data.payment_method!=='cashfree'&&<button className="button button--outline" disabled={cancel.isPending} onClick={()=>{
          if(window.confirm('Cancel this order and release its reserved stock?'))cancel.mutate()
        }}>Cancel order</button>}
        {data.can_request_return&&(data.return_items===null||data.return_items.some(item=>item.available>0))&&
          <Link className="button button--outline" to={`/account?tab=returns&order=${id}`}>Request a return</Link>}
        {(['shipped','out_for_delivery','delivered','return_requested','returned','refunded'].includes(data.status)||
          !data.tracking.platform_stage&&['confirmed','processing','packed'].includes(data.status))&&
          <button className="button button--outline" disabled={invoice.isPending} onClick={()=>invoice.mutate()}>Invoice</button>}
        {paid&&<button className="button button--outline" disabled={document.isPending} onClick={()=>document.mutate('storefront-receipt')}>Payment receipt</button>}
        {refunded&&<button className="button button--outline" disabled={document.isPending} onClick={()=>document.mutate('storefront-refund')}>Refund record</button>}
      </div>
      {(cancel.error??invoice.error??document.error)&&<p className="account-error" role="alert">{(cancel.error??invoice.error??document.error)?.message}</p>}
    </>}
  </div>
}

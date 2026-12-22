import {useState} from 'react'
import {useMutation,useQuery,useQueryClient} from '@tanstack/react-query'
import {Link,useNavigate,useParams,useSearchParams} from 'react-router-dom'
import {Download,Search} from 'lucide-react'
import {adminDataService} from '../../services/adminData'
import {catalogVendors} from '../../services/catalogVendors'
import {productService} from '../../services/product'
import { useAdmin } from '../../context/AdminContext'
import { useAuth } from '../../context/AuthContext'
import { hasAdminMfa } from '../../lib/adminMfa'
import { CatalogOrderExpenses } from './vendors/CatalogOrderFinance'
import { VendorDialog } from './vendors/shared'
import { fulfilmentLabels } from './vendors/format'
import { AdminPagination } from '../../components/admin/AdminPagination'
import { allPages, downloadAdminCsv } from '../../lib/adminTable'
import { CoreFulfilmentPanel } from './CoreFulfilmentPanel'
import { coreFulfilment, fulfilmentLabel } from '../../services/coreFulfilment'
import { logisticsOrderPath,logisticsRoot } from '../../lib/logisticsRoutes'
import { formatPrice } from '../../lib/format'
import type {Database} from '../../types/database.types'

type OrderStatus = Database['public']['Enums']['order_status']
type ShipmentInput = {
  courier:string
  trackingNumber:string
  trackingUrl:string
  estimated:string
  status:Database['public']['Enums']['fulfilment_status']
}
type OrderDetailData = Awaited<ReturnType<typeof adminDataService.order>>

const next:Record<string,OrderStatus[]> = {
  pending:['confirmed','cancelled'],confirmed:['processing','cancelled'],processing:['packed','cancelled'],
  packed:['shipped','cancelled'],shipped:['out_for_delivery','delivered'],out_for_delivery:['delivered'],
  delivered:['return_requested'],return_requested:['returned','delivered'],returned:['refunded'],
}
const filters = ['pending','confirmed','preparing','awaiting_inspection','inspection_failed','ready_to_pack',
  'packed','ready_for_dispatch','shipped','out_for_delivery','delivered','cancelled','return_requested','returned','refunded']

export default function AdminOrders() {
  const {id}=useParams()
  const [search,setSearch]=useState('')
  const [status,setStatus]=useState('all')
  const [page,setPage]=useState(1)
  const [selectedId,setSelectedId]=useState(id??'')
  const client=useQueryClient()
  const query=useQuery({queryKey:['admin','orders',page,search,status],queryFn:()=>adminDataService.ordersPage(page,search,status)})
  const detail=useQuery({queryKey:['admin','order',selectedId],queryFn:()=>adminDataService.order(selectedId),enabled:Boolean(selectedId)})
  const refresh=()=>{
    void client.invalidateQueries({queryKey:['admin','orders']})
    void detail.refetch()
  }
  const transition=useMutation({mutationFn:({status,note}:{status:OrderStatus;note:string})=>
    adminDataService.updateOrderStatus(selectedId,status,note),onSuccess:refresh})
  const rows=query.data?.rows??[]
  const exportList=useMutation({mutationFn:()=>allPages(next=>adminDataService.ordersPage(next,search,status)),onSuccess:rows=>{
    downloadAdminCsv('orders.csv',['Order','Status','Payment status','Total (paise)','Created'],
      rows.map(row=>[row.order_number,row.stage??row.status,row.payment_status,row.total_paise,row.created_at]))
  }})
  return <>
    <header className="admin-page-header">
      <div><h1>Orders</h1><p>Manage preparation, packing, shipment tracking and order exceptions.</p></div>
      <button className="admin-button" disabled={exportList.isPending} onClick={()=>exportList.mutate()}><Download/>Export</button>
    </header>
    <div className="admin-toolbar">
      <div className="admin-search" style={{width:330}}><Search/>
        <input aria-label="Search orders" value={search} onChange={event=>{setSearch(event.target.value);setPage(1)}} placeholder="Order, email or phone"/>
      </div>
      <select aria-label="Filter order status" value={status} onChange={event=>{setStatus(event.target.value);setPage(1)}}>
        <option value="all">All statuses</option>
        {filters.map(value=><option value={value} key={value}>{value==='return_requested'?'Return requested':fulfilmentLabel(value)}</option>)}
      </select>
    </div>
    {(query.error??exportList.error)&&<p role="alert" className="admin-error">{(query.error??exportList.error)?.message}</p>}
    <div className="admin-split">
      <div><div className="admin-table-wrap"><table className="admin-table">
        <thead><tr><th>Order</th><th>Customer</th><th>Status</th><th>Payment</th><th>Total</th><th>Placed</th></tr></thead>
        <tbody>{rows.map(row=><tr key={row.id}>
          <td><button className="admin-button" onClick={()=>setSelectedId(row.id)}>{String(row.order_number)}</button></td>
          <td>{String(row.email??row.phone??row.user_id)}</td>
          <td><span className={`admin-status ${row.status}`}>{fulfilmentLabel(String(row.stage??row.status))}</span></td>
          <td><span className={`admin-status ${row.payment_status}`}>{String(row.payment_status)}</span></td>
          <td>{formatPrice(Number(row.total_paise)/100)}</td>
          <td>{new Date(String(row.created_at)).toLocaleDateString('en-IN')}</td>
        </tr>)}</tbody>
      </table></div>
      {query.isPending?<p role="status">Loading orders…</p>:!rows.length&&!query.error?<p>No matching orders.</p>:null}
      <AdminPagination page={page} count={query.data?.count??0} change={setPage}/>
      </div>
      {selectedId&&detail.isPending&&<p role="status">Loading order…</p>}
      {selectedId&&detail.error&&<p role="alert" className="admin-error">{detail.error.message}</p>}
      {selectedId&&detail.data&&<OrderDetail key={selectedId} data={detail.data} onClose={()=>setSelectedId('')}
        onTransition={(status,note)=>transition.mutate({status,note})}
        busy={transition.isPending} error={transition.error?.message}/>}
    </div>
  </>
}

export function LogisticsOrder() {
  const {id}=useParams()
  const [params]=useSearchParams()
  const navigate=useNavigate()
  const client=useQueryClient()
  const query=useQuery({queryKey:['admin','order',id],queryFn:()=>adminDataService.order(id!),enabled:Boolean(id)})
  const shipment=useMutation({mutationFn:(values:ShipmentInput)=>adminDataService.upsertShipment({orderId:id!,...values}),
    onSuccess:()=>{void query.refetch();void client.invalidateQueries({queryKey:['admin','logistics']})}})
  const transition=useMutation({mutationFn:({status,note}:{status:OrderStatus;note:string})=>adminDataService.updateOrderStatus(id!,status,note),
    onSuccess:()=>{void query.refetch();void client.invalidateQueries({queryKey:['admin','logistics']})}})
  return <>
    <header className="admin-page-header"><div><h1>Shipment and dispatch</h1></div>
      <Link className="admin-button" to={`${logisticsRoot}/dispatch`}>Pending dispatch</Link>
      <Link className="admin-button" to={`/admin/orders/${id}`}>View related order</Link>
    </header>
    {query.isPending&&<p role="status">Loading order and parcels…</p>}
    {query.error&&<p role="alert" className="admin-error">{query.error.message}</p>}
    {query.data&&<OrderDetail key={id} data={query.data} onClose={()=>navigate(`${logisticsRoot}/shipments`)}
      onTransition={(status,note)=>transition.mutate({status,note})} onShipment={values=>shipment.mutate(values)}
      selectedParcel={params.get('parcel')} busy={transition.isPending||shipment.isPending}
      error={transition.error?.message??shipment.error?.message}/>}
  </>
}

function OrderDetail({data,onClose,onTransition,onShipment,selectedParcel,busy,error}:{
  data:OrderDetailData;onClose:()=>void;onTransition:(status:OrderStatus,note:string)=>void
  onShipment?:(values:ShipmentInput)=>void;selectedParcel?:string|null;busy:boolean;error?:string
}) {
  const order=data.order
  const [target,setTarget]=useState<OrderStatus|''>('')
  const [note,setNote]=useState('')
  const address=order.shipping_address as Record<string,unknown>
  const current=data.shipments[0]
  const workspace=useQuery({queryKey:['admin','core-fulfilment',order.id],queryFn:()=>coreFulfilment.state(order.id),retry:false,refetchInterval:onShipment?15_000:false})
  const pilot=workspace.data&&!('historical' in workspace.data)?workspace.data:null
  const owners=new Set(data.items.flatMap(item=>{
    const snapshot=item.product_snapshot
    return snapshot&&typeof snapshot==='object'&&!Array.isArray(snapshot)&&typeof snapshot.fulfilment_owner==='string'
      ? [snapshot.fulfilment_owner] : []
  }))
  const ownership=pilot?'Platform-owned':owners.size>1?'Mixed platform and vendor':
    owners.has('vendor')?'Vendor-managed':owners.has('platform')?'Platform-owned (historical)':'Historical allocation'
  return <aside className="admin-panel admin-detail">
    <header>
      <div><h2>{order.order_number}</h2><p>{new Date(order.created_at).toLocaleString('en-IN')}</p></div>
      <button className="admin-icon-button" aria-label="Close order details" onClick={onClose}>×</button>
    </header>
    {error&&<p className="admin-error" role="alert">{error}</p>}
    <dl className="admin-kv">
      <dt>Customer</dt><dd>{order.email??order.phone??order.user_id}</dd>
      <dt>Delivery address</dt><dd>{Object.values(address).filter(Boolean).join(', ')}</dd>
      <dt>Fulfilment ownership</dt><dd>{ownership}</dd>
      <dt>Payment status</dt><dd><span className={`admin-status ${order.payment_status}`}>{order.payment_status}</span></dd>
      <dt>Subtotal</dt><dd>{formatPrice(order.subtotal_paise/100)}</dd>
      <dt>Discount</dt><dd>{formatPrice(order.discount_paise/100)}</dd>
      <dt>Shipping</dt><dd>{formatPrice(order.shipping_paise/100)}</dd>
      <dt>Tax</dt><dd>{formatPrice(order.tax_paise/100)}</dd>
      <dt>Total</dt><dd><strong>{formatPrice(order.total_paise/100)}</strong></dd>
    </dl>
    {workspace.isPending&&<p role="status">Loading fulfilment…</p>}
    {workspace.error&&<p role="alert" className="admin-error">{workspace.error.message}</p>}
    {workspace.isSuccess&&onShipment&&<CoreFulfilmentPanel data={data} state={workspace.data} selectedParcel={selectedParcel}/>}
    {workspace.isSuccess&&!onShipment&&<>
      <h2>Shipment summary</h2>
      <p>{pilot?fulfilmentLabel(pilot.stage):data.shipments.length?`${data.shipments.length} recorded shipments`:'No shipments recorded'}</p>
      {pilot?.packages.filter(parcel=>!parcel.voided_at).map(parcel=><p key={parcel.id}>
        {parcel.shipment?.tracking_number??'Unassigned parcel'} · {fulfilmentLabel(parcel.local_delivery?.milestone??parcel.shipment?.manual_status??'packed')}
      </p>)}
      <Link className="admin-button" to={logisticsOrderPath(order.id)}>View Shipment</Link>
      {!pilot&&<OrderOperations data={data}/>}
    </>}
    {workspace.isSuccess&&!pilot&&<>
      {Boolean(next[order.status]?.length)&&<div className="admin-form">
        <label className="admin-field full">Next status<select value={target} onChange={event=>setTarget(event.target.value as OrderStatus|'')}>
          <option value="">Select transition</option>
          {next[order.status]?.map(value=><option value={value} key={value}>{value.replaceAll('_',' ')}</option>)}
        </select></label>
        <label className="admin-field full">Internal note<textarea rows={3} value={note} onChange={event=>setNote(event.target.value)}/></label>
        <button className="admin-button primary" disabled={!target||busy} onClick={()=>target&&onTransition(target,note)}>Update status</button>
      </div>}
      {onShipment&&<><h2>Shipment</h2>
      <form className="admin-form" onSubmit={event=>{
        event.preventDefault()
        const form=new FormData(event.currentTarget)
        onShipment({courier:String(form.get('courier')),trackingNumber:String(form.get('tracking')),
          trackingUrl:String(form.get('url')),estimated:String(form.get('estimated')),
          status:String(form.get('shipment_status')) as ShipmentInput['status']})
      }}>
        <label className="admin-field">Courier<input name="courier" defaultValue={current?.provider??''} required/></label>
        <label className="admin-field">Tracking number<input name="tracking" defaultValue={current?.tracking_number??''} required/></label>
        <label className="admin-field full">Tracking URL<input name="url" type="url" defaultValue={current?.tracking_url??''}/></label>
        <label className="admin-field">Estimated delivery<input name="estimated" type="date" defaultValue={current?.estimated_delivery_date??''} required/></label>
        <label className="admin-field">Shipment status<select name="shipment_status" defaultValue={current?.status??'unfulfilled'}>
          {['unfulfilled','processing','shipped','delivered'].map(value=><option key={value}>{value}</option>)}
        </select></label>
        <button className="admin-button primary" disabled={busy}>Save shipment</button>
      </form></>}
    </>}
    <h2>Status history</h2>
    {data.history.map(item=><p key={item.id}>{new Date(String(item.created_at)).toLocaleString('en-IN')} ·
      {String(item.from_status??'created')} → {String(item.to_status)}</p>)}
  </aside>
}

function OrderOperations({data}:{data:Awaited<ReturnType<typeof adminDataService.order>>}) {
  const order=data.order
  const {session}=useAuth()
  const {isAdmin}=useAdmin()
  const allowed=isAdmin&&hasAdminMfa(session)
  const client=useQueryClient()
  const [line,setLine]=useState<{id:string;name:string;operation:'cancel'|'reassign'}>()
  const [payment,setPayment]=useState(false)
  const [message,setMessage]=useState('')
  const allocations=useQuery({queryKey:['admin','catalog-order-allocations',order.id],
    queryFn:()=>catalogVendors.allocations(order.id),enabled:allowed,retry:false})
  const mutate=useMutation({
    mutationFn:async (value:string)=>{
      if (!line) await catalogVendors.recordCod(order.id,value)
      else if (line.operation==='cancel') await catalogVendors.cancelLine(line.id,value)
      else await catalogVendors.reassignLine(line.id,value)
    },
    onSuccess:async ()=>{
      setMessage(line?(line.operation==='cancel'?'Order item cancelled.':'Order item reassigned.'):'COD collection recorded.')
      setLine(undefined)
      setPayment(false)
      await Promise.all([
        client.invalidateQueries({queryKey:['admin','orders']}),
        client.invalidateQueries({queryKey:['admin','order',order.id]}),
        allocations.refetch(),
      ])
    },
  })
  const ready=allocations.data?.filter(allocation=>allocation.can_consolidate)??[]
  const consolidate=useMutation({
    mutationFn:(form:FormData)=>catalogVendors.consolidate(order.id,form.getAll('fulfilment').map(String),{
      courier:String(form.get('courier')),tracking_number:String(form.get('tracking')),
      tracking_url:String(form.get('tracking_url')),expected_delivery_at:String(form.get('delivery')??'')||null,
    }),
    onSuccess:async()=>{await allocations.refetch();setMessage('Consolidated dispatch recorded.')},
  })
  const canCancel=allowed&&Boolean(allocations.data?.length)&&
    !allocations.data?.some(item=>['shipped','delivered','returned'].includes(item.status))&&
    data.items.filter(item=>!item.cancelled_at).length>1&&order.payment_method==='cod'&&order.payment_status==='pending'&&
    ['confirmed','processing','packed'].includes(order.status)
  return <>
    {message&&<p role="status">{message}</p>}
    <h2>Order items</h2>
    {data.items.map(item=>{
      const snapshot=item.product_snapshot && typeof item.product_snapshot==='object'&&!Array.isArray(item.product_snapshot)?item.product_snapshot:null
      return <div className="admin-product-cell admin-assignment-card" key={item.id}>
        {typeof snapshot?.image_path==='string'&&<img src={productService.publicImageUrl(snapshot.image_path)} alt="" loading="lazy"/>}
        <div>
          <strong>{String(item.product_name)} × {String(item.quantity)}</strong>
          <p>{String(item.variant_name??item.sku??'')} · {formatPrice(Number(item.unit_price_paise)/100)} per unit</p>
          <p>{item.cancelled_at?'Cancelled':formatPrice(Number(item.line_total_paise)/100)}
            {Number(item.discount_paise)>0&&` · Discount ${formatPrice(Number(item.discount_paise)/100)}`}</p>
          {item.cancellation_reason&&<p>{String(item.cancellation_reason)}</p>}
          {canCancel&&!item.cancelled_at&&<button className="admin-button" onClick={()=>{mutate.reset();setLine({id:item.id,name:String(item.product_name),operation:'cancel'})}}>Cancel item</button>}
        </div>
      </div>
    })}
    {allowed&&order.status==='delivered'&&order.payment_method==='cod'&&order.payment_status==='pending'&&
      <button className="admin-button" onClick={()=>{mutate.reset();setPayment(true)}}>Record COD collection</button>}
    {(line||payment)&&<VendorDialog title={line?`${line.operation==='cancel'?'Cancel':'Reassign'} ${line.name}`:'Record COD collection'} close={()=>{setLine(undefined);setPayment(false)}} busy={mutate.isPending}>
      <form className="admin-form" onSubmit={event=>{event.preventDefault();mutate.mutate(String(new FormData(event.currentTarget).get('value')))}} >
        {line?<label className="admin-field full">{line.operation==='cancel'?'Cancellation reason':'Reassignment reason'}<textarea name="value" required minLength={3} maxLength={2000}/></label>:
          <><label className="admin-field full">Confirmed collection reference<input name="value" required minLength={4} maxLength={180}/></label>
            <label className="admin-check full"><input type="checkbox" required/>I verified receipt of {formatPrice(order.total_paise/100)}.</label></>}
        {mutate.error&&<p role="alert" className="admin-error full">{mutate.error.message}</p>}
        <button className="admin-button primary" disabled={mutate.isPending}>{line?(line.operation==='cancel'?'Confirm cancellation':'Assign to confirmed replacement vendor'):'Record receipt'}</button>
        <button className="admin-button" type="button" onClick={()=>{setLine(undefined);setPayment(false)}} disabled={mutate.isPending}>Close</button>
      </form>
    </VendorDialog>}
    <details className="admin-assignment-card">
      <summary>Payment transactions</summary>
      {data.payments.length===0?<p>No payment receipt recorded.</p>:data.payments.map(entry=><p key={entry.id}>
        {String(entry.provider)} · {String(entry.provider_payment_id??'Reference pending')} · {String(entry.status)} · {formatPrice(Number(entry.amount_paise)/100)}
      </p>)}
    </details>
    {allowed&&<CatalogOrderExpenses id={order.id}/>}
    {allowed&&<section aria-label="Vendor fulfilments">
      <h2>Vendor fulfilments</h2>
      {allocations.isPending&&<p role="status">Loading allocations…</p>}
      {allocations.error&&<p className="admin-error" role="alert">{allocations.error.message}</p>}
      {allocations.data?.length===0&&<p>No vendor allocation for this order.</p>}
      {ready.length>1&&<details className="admin-assignment-card">
        <summary>Dispatch a consolidated parcel</summary>
        <form className="admin-form" onSubmit={event=>{event.preventDefault();consolidate.mutate(new FormData(event.currentTarget))}}>
          {ready.map(allocation=><label key={allocation.id} className="admin-check full"><input type="checkbox" name="fulfilment" value={allocation.id}/>{allocation.vendor_name}</label>)}
          <label className="admin-field">Courier<input name="courier" required maxLength={120}/></label>
          <label className="admin-field">Tracking number<input name="tracking" required maxLength={120}/></label>
          <label className="admin-field">Tracking URL<input name="tracking_url" type="url" maxLength={500}/></label>
          <label className="admin-field">Expected delivery<input name="delivery" type="date"/></label>
          {consolidate.error&&<p className="admin-error full" role="alert">{consolidate.error.message}</p>}
          <button className="admin-button" disabled={consolidate.isPending}>Confirm consolidated dispatch</button>
        </form>
      </details>}
      {allocations.data?.map(allocation=><section className="admin-assignment-card" key={allocation.id}>
        <Link to={`/admin/vendors/orders/${allocation.id}`}>{allocation.vendor_name}</Link>
        <p>{fulfilmentLabels[allocation.status]??allocation.status} · Supply total {formatPrice(allocation.earnings)}</p>
        {allocation.items?.map(item=><div key={item.id} className="admin-product-cell">
          {item.image_path&&<img src={productService.publicImageUrl(item.image_path)} alt="" loading="lazy"/>}
          <div><strong>{item.name} × {item.quantity}</strong><p>{item.variant} · {formatPrice(item.supply_price_paise/100)} per unit</p>
            {item.status==='cancelled'&&<p>Cancelled</p>}
            {item.status!=='cancelled'&&['new','accepted','processing'].includes(allocation.status)&&['confirmed','processing','packed'].includes(order.status)&&
              <button className="admin-button" onClick={()=>{mutate.reset();setLine({id:item.catalog_order_item_id,name:item.name,operation:'reassign'})}}>Reassign item</button>}
          </div>
        </div>)}
      </section>)}
    </section>}
  </>
}

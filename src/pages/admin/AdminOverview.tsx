/* eslint-disable react-hooks/purity */
import {useState} from 'react'
import {useQuery} from '@tanstack/react-query'
import {Link} from 'react-router-dom'
import {AlertTriangle,Boxes,CalendarDays,IndianRupee,Package,RefreshCw,ShoppingBag,Users,Plus,FolderPlus,ImagePlus,TicketPercent,ArrowRight} from 'lucide-react'
import {adminDataService} from '../../services/adminData'
import {catalogVendors} from '../../services/catalogVendors'
import {useAdmin} from '../../context/AdminContext'
import {reportDate,reportPeriod} from '../../lib/reportPeriod'
import {useAuth} from '../../context/AuthContext'
import {hasAdminMfa} from '../../lib/adminMfa'
import {studioManagement,managementKey} from '../../features/studio-management/api'
import {CompactVendorOverview} from './vendors/VendorOverview'

const money=(paise:number)=>new Intl.NumberFormat('en-IN',{style:'currency',currency:'INR',maximumFractionDigits:0}).format(paise/100)
const dateValue=reportDate

export default function AdminOverview(){
  const today=new Date(),monthAgo=new Date(Date.now()-29*86400000),[from,setFrom]=useState(dateValue(monthAgo)),[to,setTo]=useState(dateValue(today))
  const query=useQuery({queryKey:['admin','dashboard',from,to],queryFn:()=>{const period=reportPeriod(from,to);return adminDataService.dashboard(period.from,period.to)},enabled:Boolean(from&&to&&from<=to)})
  const {session}=useAuth()
  const {isAdmin}=useAdmin()
  const operational=useQuery({queryKey:['admin','catalog-operations-summary'],queryFn:catalogVendors.operationalSummary,
    enabled:isAdmin&&hasAdminMfa(session),retry:false,refetchInterval:60_000})
  const studio=useQuery({queryKey:[...managementKey,'overview'],queryFn:studioManagement.overview,
    enabled:isAdmin&&hasAdminMfa(session),retry:false})
  const data=query.data,maxDaily=Math.max(...(data?.dailySales.map(item=>item.value)??[1])),maxCategory=Math.max(...(data?.categorySales.map(item=>item.value)??[1]))
  return <><header className="admin-page-header admin-dashboard-heading"><div><h1>Dashboard</h1><p>Live store operations and catalogue health.</p></div><div className="admin-date-range"><CalendarDays/><label>From<input type="date" value={from} onChange={event=>setFrom(event.target.value)}/></label><label>To<input type="date" value={to} onChange={event=>setTo(event.target.value)}/></label><button onClick={()=>void query.refetch()} aria-label="Refresh dashboard"><RefreshCw/></button></div></header>
  {query.isError&&<div className="admin-error">Dashboard data could not be loaded. {query.error.message} Try refreshing the page.</div>}
  {query.isLoading?<Loading/>:data&&<>
    <section className="admin-metrics admin-metrics-primary"><Metric icon={IndianRupee} label="Gross collections" value={money(data.revenue)} note={`Today ${money(data.todaySales)}`}/><Metric icon={ShoppingBag} label="Total orders" value={data.totalOrders} note={`${data.orders.pending??0} pending`}/><Metric icon={Package} label="Total products" value={data.totalProducts} note={`${data.publishedProducts} published · ${data.draftProducts} draft`}/><Metric icon={Users} label="Total customers" value={data.customers} note="Registered profiles"/><Metric icon={AlertTriangle} label="Low stock" value={data.lowStock} note={`${data.outOfStock} out of stock`} warning={data.lowStock>0}/></section>
    <section className="admin-status-strip">
      <span><b>{money(data.bookedOrderValue)}</b> Booked order value</span>
      <span><b>{money(data.pendingPaymentValue)}</b> Pending collections</span>
      <span><b>{money(data.codCollections)}</b> Verified COD</span>
      <span><b>{money(data.refunds)}</b> Completed refunds</span>
      {data.cashfreeCollections!=null&&<span><b>{money(data.cashfreeCollections)}</b> Cashfree collections</span>}
      {data.cashfreePendingRefunds!=null&&<span><b>{money(data.cashfreePendingRefunds)}</b> Pending Cashfree refunds</span>}
      {data.cashfreePaymentExceptions!=null&&<span><b>{data.cashfreePaymentExceptions}</b> Cashfree exceptions</span>}
      {data.cashfreeSettlements!==undefined&&<span><b>{data.cashfreeSettlements===null?'Unavailable':money(data.cashfreeSettlements)}</b> Cashfree settlements</span>}
      <span><b>{money(data.cancelledOrderValue)}</b> Cancelled order value</span><span><b>{data.orders.confirmed??0}</b> Confirmed</span><span><b>{data.orders.processing??0}</b> Processing</span><span><b>{data.orders.delivered??0}</b> Delivered</span><span><b>{data.orders.cancelled??0}</b> Cancelled</span><span><b>{data.pendingReturns}</b> Pending returns</span><span><b>{money(data.netSales)}</b> Net collections</span></section>
    <div className="admin-dashboard-grid"><Panel title="Sales overview" note="Recorded collections by date · Asia/Kolkata" wide><div className="admin-chart admin-chart-line" aria-label="Daily sales chart">{data.dailySales.length?data.dailySales.map(item=><span key={item.date} style={{height:`${Math.max(4,item.value/maxDaily*100)}%`}} data-value={`${new Date(item.date).toLocaleDateString('en-IN',{day:'numeric',month:'short'})}: ${money(item.value)}`}><i/></span>):<Empty text="Sales will appear after the first confirmed collection."/>}</div></Panel><Panel title="Category-wise sales" note="Booked active lines"><div className="admin-bars">{data.categorySales.length?data.categorySales.map(item=><div className="admin-bar" key={item.name}><span>{item.name}</span><i><span style={{width:`${item.value/maxCategory*100}%`}}/></i><b>{money(item.value)}</b></div>):<Empty text="Category performance will appear after order booking."/>}</div></Panel></div>
    {isAdmin&&<section className="admin-quick-actions"><h2>Quick actions</h2><div><Quick to="/admin/products/new" icon={Plus} label="Add Product" primary/><Quick to="/admin/categories" icon={FolderPlus} label="Create Category"/><Quick to="/admin/inventory" icon={Boxes} label="Update Inventory"/><Quick to="/admin/orders" icon={ShoppingBag} label="Manage Orders"/><Quick to="/admin/banners" icon={ImagePlus} label="Upload Banner"/><Quick to="/admin/coupons" icon={TicketPercent} label="Create Coupon"/></div></section>}
    <div className="admin-dashboard-grid admin-dashboard-lists"><Panel title="Recent orders" action="/admin/orders"><SimpleTable headers={['Order','Status','Total']} rows={data.recentOrders.map(order=>[order.order_number,<Status value={order.status}/>,money(order.total_paise)])}/></Panel><Panel title="Bestselling products" action="/admin/products"><SimpleTable headers={['Product','Units','Revenue']} rows={data.bestsellers.map(item=>[item.name,item.quantity,money(item.revenue)])}/></Panel><Panel title="Inventory alerts" action="/admin/inventory"><SimpleTable headers={['Product','SKU','Available']} rows={data.inventoryAlerts.map(item=>[item.name,item.sku,<span className="admin-status pending" key={item.id}>{item.available}</span>])}/></Panel><Panel title="Recent customers" action="/admin/customers"><SimpleTable headers={['Customer','Joined']} rows={data.recentCustomers.map(item=>[item.full_name,new Date(item.created_at).toLocaleDateString('en-IN')])}/></Panel></div>
  </>}
  {operational.data&&<Panel title="Vendor operations" action="/admin/vendors/orders">
    <SimpleTable headers={['Operation','Count']} rows={[
      ['Vendors',operational.data.vendors],['Approved vendors',operational.data.approved_vendors],
      ['Awaiting approval',operational.data.approval_queue],['Assigned products',operational.data.assigned],
      ['Unassigned products',operational.data.unassigned],['Available products',operational.data.available],
      ['Out of stock',operational.data.out_of_stock],['Orders today',operational.data.orders_today],
      ['Awaiting vendor acceptance',operational.data.awaiting_acceptance],['Preparing',operational.data.preparing],
      ['Ready for pickup',operational.data.ready_for_pickup],['In transit',operational.data.in_transit],
      ['Delivered fulfilments',operational.data.delivered],['Pending settlements',operational.data.pending_settlements],
      ...(studio.data ? [
        ['Customization requests awaiting review',studio.data.metrics.new_requests+studio.data.metrics.under_review],
        ['Pending Custom Studio quotations',studio.data.metrics.pending_quotations],
      ] : []),
    ]}/>
  </Panel>}
  {isAdmin&&<CompactVendorOverview/>}</>
}

function Metric({icon:Icon,label,value,note,warning=false}:{icon:typeof Package;label:string;value:string|number;note:string;warning?:boolean}){return <div className={`admin-metric ${warning?'is-warning':''}`}><span className="admin-metric-icon"><Icon/></span><div><span>{label}</span><strong>{value}</strong><small>{note}</small></div></div>}
function Panel({title,note,action,wide=false,children}:{title:string;note?:string;action?:string;wide?:boolean;children:React.ReactNode}){return <section className={`admin-panel ${wide?'admin-panel-wide':''}`}><header><div><h2>{title}</h2>{note&&<p>{note}</p>}</div>{action&&<Link to={action}>View all <ArrowRight/></Link>}</header>{children}</section>}
function Quick({to,icon:Icon,label,primary=false}:{to:string;icon:typeof Plus;label:string;primary?:boolean}){return <Link className={`admin-quick-action ${primary?'primary':''}`} to={to}><Icon/><span>{label}</span></Link>}
function Empty({text}:{text:string}){return <div className="admin-empty"><div><AlertTriangle/><h3>No data yet</h3><p>{text}</p></div></div>}
function SimpleTable({headers,rows}:{headers:string[];rows:React.ReactNode[][]}){return rows.length?<div className="admin-table-wrap admin-table-compact"><table className="admin-table"><thead><tr>{headers.map(header=><th key={header}>{header}</th>)}</tr></thead><tbody>{rows.map((row,index)=><tr key={index}>{row.map((cell,cellIndex)=><td key={cellIndex}>{cell}</td>)}</tr>)}</tbody></table></div>:<Empty text="Records will appear here when available."/>}
function Status({value}:{value:string}){return <span className={`admin-status ${value}`}>{value.replaceAll('_',' ')}</span>}
function Loading(){return <div className="admin-metrics">{Array.from({length:5},(_,index)=><div className="admin-metric" key={index}><div className="admin-skeleton"/><div className="admin-skeleton" style={{marginTop:12,height:24}}/></div>)}</div>}

import {useState} from 'react'
import {useMutation,useQuery} from '@tanstack/react-query'
import {Link,Navigate,useLocation,useParams,useSearchParams} from 'react-router-dom'
import {AdminPagination} from '../../components/admin/AdminPagination'
import {allPages,downloadAdminCsv} from '../../lib/adminTable'
import {formatPrice} from '../../lib/format'
import {logisticsOrderPath,logisticsRoot,logisticsSections,type LogisticsSection} from '../../lib/logisticsRoutes'
import {fulfilmentLabel} from '../../services/coreFulfilment'
import {logistics,type LogisticsFilters,type LogisticsResult,type LogisticsRow,type LogisticsPerformance} from '../../services/logistics'
import {useAdmin} from '../../context/AdminContext'
import {CoreShippingSettings} from './CoreShippingSettings'
import {DeliveryPartners} from './DeliveryPartners'
import {RiderManagement} from './RiderManagement'
import {SameDayDelivery} from './SameDayDelivery'
import {CoverageSettings,LogisticsPreferences,RateOverrides} from './LogisticsConfiguration'
import {LogisticsDeliveryReview} from './LogisticsDeliveryReview'
import {LogisticsSettlements} from './LogisticsSettlements'

export function LogisticsReturnRedirect() {
  const {search}=useLocation()
  return <Navigate replace to={`${logisticsRoot}/returns${search}`}/>
}

const queues:Partial<Record<LogisticsSection,NonNullable<LogisticsFilters['queue']>>> = {
  overview:'overview', shipments:'all', dispatch:'dispatch', couriers:'couriers', exceptions:'exceptions', reports:'reports',
}
const statuses=['awaiting_packing','awaiting_assignment','created','ready_for_handover','handed_over','in_transit','out_for_delivery',
  'delivered','delivery_delayed','delivery_failed','delivery_exception','returned_to_origin','returned_to_warehouse','cancelled']
const labels:Record<string,string>={awaiting_packing:'Awaiting packing',awaiting_assignment:'Pending partner assignment',
  new:'Awaiting response',accepted:'Accepted',declined:'Declined'}
const label=(value:string)=>labels[value]??fulfilmentLabel(value)
const metrics:Record<string,string>={
  shipments:'Total shipments',awaiting_packing:'Awaiting packing',awaiting_assignment:'Pending partner assignment',
  pending_dispatch:'Pending dispatch',ready_for_handover:'Ready for handover',in_transit:'In transit',
  out_for_delivery:'Out for delivery',delivered:'Delivered',delayed:'Delayed shipments',failed:'Failed deliveries',returned:'Returned shipments',
  expense_paise:'Recorded outbound logistics expenses',
}

export default function AdminLogistics() {
  const {section}=useParams()
  const current=logisticsSections.find(([,path])=>path===section)
  if(!current)return <p role="alert">This logistics page is unavailable.</p>
  const [title,path]=current
  return <div className="admin-logistics-workspace">
    <header className="admin-page-header"><div><h1>{title}</h1></div></header>
    {path==='partners'&&<DeliveryPartners/>}
    {path==='riders'&&<RiderManagement/>}
    {path==='same-day'&&<SameDayDelivery/>}
    {path==='locations'&&<CoverageSettings/>}
    {path==='rates'&&<><CoreShippingSettings section="rates"/><RateOverrides/></>}
    {path==='settings'&&<><CoreShippingSettings section="settings"/><LogisticsPreferences/></>}
    {path==='settlements'&&<LogisticsSettlements/>}
    {path==='proof'&&<LogisticsDeliveryReview kind="proof"/>}
    {path==='exceptions'&&<LogisticsDeliveryReview kind="exception"/>}
    {queues[path]&&<LogisticsQueue key={path} section={path} queue={queues[path]}/>}
  </div>
}

function LogisticsQueue({section,queue}:{section:LogisticsSection;queue:LogisticsFilters['queue']}) {
  const [params]=useSearchParams()
  const [page,setPage]=useState(1)
  const [filters,setFilters]=useState<LogisticsFilters>(()=>({partner:params.get('partner')??undefined}))
  const [report,setReport]=useState('reports')
  const {isAdmin}=useAdmin()
  const selectedQueue=section==='reports'&&report==='dispatch'?'dispatch':section==='reports'&&report==='exceptions'?'exceptions':queue
  const args={...filters,page,queue:selectedQueue}
  const records=useQuery({queryKey:['admin','logistics',args],queryFn:()=>logistics.read(args),refetchInterval:20_000})
  const finances=useQuery({queryKey:['admin','logistics-finance'],queryFn:()=>logistics.finance(),
    enabled:isAdmin&&section==='overview',refetchInterval:20_000})
  const performance=useQuery({queryKey:['admin','logistics-performance',filters.from_day,filters.to_day,filters.partner],
    queryFn:()=>logistics.performance(filters.from_day,filters.to_day,filters.partner),enabled:section==='overview',refetchInterval:20_000})
  const exportRows=useMutation({mutationFn:()=>allPages(p=>logistics.read({...args,page:p})),onSuccess:rows=>
    downloadAdminCsv(`logistics-${section}.csv`,['Shipment','Order','Customer','City','State','PIN','Partner','External reference','Status','Partner response','Pickup acknowledgement',
      'Expected delivery','Customer shipping (order total, paise)','Partner charge (parcel, paise)','Packaging (paise)','Activity'],
      rows.map(row=>[row.tracking_number,row.order_number,row.customer,row.city,row.state,row.pin,row.partner,row.partner_reference,
        label(row.milestone),row.assignment_response,row.pickup_acknowledged_at,row.estimated_delivery_date,row.shipping_paise,row.charge_paise,row.packaging_paise,row.activity_at]))})
  const update=(key:keyof LogisticsFilters,value:string)=>{setFilters(current=>({...current,[key]:value||undefined}));setPage(1)}
  const error=records.error??exportRows.error??finances.error??performance.error
  return <>
    <div className="admin-toolbar">
      {section==='reports'&&<label>Report <select value={report} onChange={e=>{
        const value=e.target.value;setReport(value);setPage(1)
        setFilters(current=>({...current,milestone:value==='delivery_delayed'||value==='delivery_failed'?value:undefined}))
      }}>
        <option value="reports">Shipment activity and expenses</option><option value="dispatch">Pending dispatch</option>
        <option value="delivery_delayed">Delivery delays</option><option value="delivery_failed">Failed deliveries</option>
        <option value="exceptions">All delivery exceptions</option>
      </select></label>}
      <label>Search <input value={filters.search??''} maxLength={160} onChange={e=>update('search',e.target.value)} placeholder="Order or tracking reference"/></label>
      <label>From <input type="date" value={filters.from_day??''} onChange={e=>update('from_day',e.target.value)}/></label>
      <label>To <input type="date" value={filters.to_day??''} onChange={e=>update('to_day',e.target.value)}/></label>
      <label>City <select aria-label="City" value={filters.city??''} onChange={e=>update('city',e.target.value)}>
        <option value="">All cities</option>{records.data?.cities.map(city=><option key={city}>{city}</option>)}
      </select></label>
      <label>Partner <select aria-label="Partner" value={filters.partner??''} onChange={e=>update('partner',e.target.value)}>
        <option value="">All partners</option>{records.data?.partners.map(partner=><option value={partner.id} key={partner.id}>{partner.name}</option>)}
      </select></label>
      <label>Status <select aria-label="Status" value={filters.milestone??''} onChange={e=>update('milestone',e.target.value)}>
        <option value="">All statuses</option>{statuses.map(status=><option key={status} value={status}>{label(status)}</option>)}
      </select></label>
      <label>Partner response <select aria-label="Partner response" value={filters.assignment??''} onChange={e=>update('assignment',e.target.value)}>
        <option value="">All responses</option><option value="new">Awaiting response</option>
        <option value="accepted">Accepted</option><option value="declined">Declined</option>
        <option value="delayed">Pickup delayed</option><option value="acknowledged">Pickup acknowledged</option>
      </select></label>
      {section!=='overview'&&<button type="button" className="admin-button" disabled={exportRows.isPending||!records.data?.count} onClick={()=>exportRows.mutate()}>
        {exportRows.isPending?'Exporting…':'Download CSV'}
      </button>}
      {section==='reports'&&<button type="button" className="admin-button" onClick={()=>window.print()}>Print current page</button>}
    </div>
    {section==='reports'&&<div className="admin-actions"><Link to={`${logisticsRoot}/overview`}>City, partner and monthly charts</Link>
      <Link to={`${logisticsRoot}/returns`}>Returns and reverse pickup report</Link>
      {isAdmin&&<Link to={`${logisticsRoot}/settlements`}>Partner settlement report</Link>}</div>}
    {error&&<p className="admin-error" role="alert">{error.message}</p>}
    {records.isPending&&<p role="status">Loading logistics records…</p>}
    {records.data&&(section==='overview'?<Overview result={records.data} pending={finances.data?.pending} performance={performance.data??[]}/>:<>
      {records.data.rows.length?<ShipmentTable rows={records.data.rows}/>:<p>No matching shipment records.</p>}
      <AdminPagination page={page} count={records.data.count} change={setPage}/>
    </>)}
  </>
}

function ShipmentTable({rows}:{rows:LogisticsRow[]}) {
  return <div className="admin-table-wrap"><table className="admin-table">
    <thead><tr><th>Shipment</th><th>Order</th><th>Customer</th><th>City</th><th>Partner</th><th>Courier reference</th>
      <th>Status</th><th>Partner response</th><th>Expected</th><th>Customer charge</th><th>Partner charge</th><th>Actions</th></tr></thead>
    <tbody>{rows.map(row=><tr key={row.id}>
      <td>{row.tracking_number??'Pending'}</td><td><Link to={`/admin/orders/${row.order_id}`}>{row.order_number}</Link></td>
      <td>{row.customer??'—'}</td><td>{row.city??'—'}</td><td>{row.partner??'Unassigned'}</td><td>{row.partner_reference??'—'}</td>
      <td><span className={`admin-status ${row.milestone}`}>{label(row.milestone)}</span>{row.open_exception&&<p>Open exception</p>}</td>
      <td><span>{row.assignment_response?label(row.assignment_response):'—'}</span>{row.pickup_availability==='delayed'&&<p>Pickup delayed</p>}
        {row.pickup_acknowledged_at&&<p>Pickup acknowledged {new Date(row.pickup_acknowledged_at).toLocaleString('en-IN')}</p>}</td>
      <td>{row.estimated_delivery_date??'—'}</td><td>{formatPrice(row.shipping_paise/100)} per order</td>
      <td>{row.charge_paise===null?'—':formatPrice(row.charge_paise/100)}</td>
      <td><Link className="admin-button" to={logisticsOrderPath(row.order_id,row.package_id??row.shipment_id)}>
        {row.shipment_id?'View shipment':'Open dispatch'}
      </Link></td>
    </tr>)}</tbody>
  </table></div>
}

function Overview({result,pending,performance}:{result:LogisticsResult;pending?:number;performance:LogisticsPerformance[]}) {
  const {metrics:values,charts}=result
  return <>
    <dl className="admin-panel admin-form">
      {Object.entries(metrics).map(([key,title])=><div key={key}><dt>{title}</dt>
        <dd><strong>{key==='expense_paise'?formatPrice(values[key]/100):values[key]}</strong></dd></div>)}
      <div><dt>Active partners</dt><dd><strong>{result.active_partners}</strong></dd></div>
      {pending!==undefined&&<div><dt>Pending partner settlements</dt><dd><strong>{pending}</strong></dd></div>}
    </dl>
    {charts&&<div className="admin-form">
      <Chart title="Shipments by city" values={charts.city}/>
      <Chart title="Shipment status" values={charts.status} formatLabel={label}/>
      <Chart title="Daily shipment volume" values={charts.day} chronological/>
      <Chart title="Monthly shipment volume" values={charts.month} chronological/>
      <Chart title="Outbound logistics expenses by month" values={charts.expenses} currency chronological/>
      <section className="admin-panel"><h2>Delivery partner performance</h2>
        <p>Success is based on verified deliveries and warehouse-confirmed returns to origin for the date and partner filters.</p>
        {!performance.length&&<p>No verified outcomes match these filters.</p>}
        {performance.map((entry,index)=>{
          const outcomes=entry.delivered+entry.returned
          const pct=Math.round(entry.delivered*100/outcomes)
          return <div key={`${entry.partner}-${index}`}>
            <p>{entry.partner} · {entry.delivered} delivered · {entry.returned} returned · {pct}% successful</p>
            <meter min={0} max={100} value={pct} aria-label={`${entry.partner} delivery success rate`}/>
            {entry.average_delivery_seconds!==null&&<p>Average delivery time {Math.round(entry.average_delivery_seconds/60)} min
              {' '}across {entry.timed_deliveries} timed deliveries</p>}
          </div>
        })}
      </section>
    </div>}
  </>
}

function Chart({title,values,currency=false,chronological=false,formatLabel=(value:string)=>value}:{
  title:string;values:Record<string,number>|null;currency?:boolean;chronological?:boolean;formatLabel?:(value:string)=>string
}) {
  const entries=Object.entries(values??{}).sort(chronological?([a],[b])=>a.localeCompare(b):([,a],[,b])=>b-a)
  const max=Math.max(1,...entries.map(([,value])=>value))
  return <section className="admin-panel"><h2>{title}</h2>{!entries.length&&<p>No records in this period.</p>}
    {entries.map(([name,value])=><div key={name}>
      <p>{formatLabel(name)} · {currency?formatPrice(value/100):value}</p>
      <meter min={0} max={max} value={value} aria-label={formatLabel(name)}/>
    </div>)}
  </section>
}

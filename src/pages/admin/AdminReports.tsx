import { useState } from 'react'
import { useMutation } from '@tanstack/react-query'
import { Download } from 'lucide-react'
import { adminDataService } from '../../services/adminData'
import { CatalogContributionReport } from './vendors/CatalogOrderFinance'
import { useAuth } from '../../context/AuthContext'
import { useAdmin } from '../../context/AdminContext'
import { reportDate,reportPeriod } from '../../lib/reportPeriod'
import { hasAdminMfa } from '../../lib/adminMfa'
import { allPages, downloadAdminCsv } from '../../lib/adminTable'

const reports=[['Financial summary','finance'],['Orders','orders'],['Products','products'],['Inventory','inventory'],
  ['Low-stock products','low-stock'],['Customers','customers'],['Coupon usage','coupon_usage'],
  ['Returns','return_requests'],['Refunds','refunds'],['Category performance','category'],['Product performance','performance']] as const
type Report=typeof reports[number][1]

async function rowsFor(type:Report,from:string,to:string):Promise<Array<Record<string,unknown>>> {
  switch(type) {
    case 'orders': return adminDataService.orders()
    case 'products': return allPages(page=>adminDataService.products(page))
    case 'inventory':
    case 'low-stock':
      return adminDataService.inventory(type==='low-stock'?'low':'all')
    case 'customers': return (await adminDataService.customers()).map(({id,full_name,created_at,orders,total_purchases})=>
      ({id,full_name,created_at,orders,total_purchases}))
    case 'category':
    case 'performance':
    case 'finance': {
      const period=reportPeriod(from||reportDate(new Date(Date.now()-29*86_400_000)),to||reportDate(new Date()))
      const data=await adminDataService.dashboard(period.from,period.to)
      if(type==='category')return data.categorySales
      if(type==='performance')return data.bestsellers
      return [{
        currency:'INR',time_zone:'Asia/Kolkata',booked_paise:data.bookedOrderValue,gross_collections_paise:data.revenue,
        pending_payment_paise:data.pendingPaymentValue,cod_collections_paise:data.codCollections,refunds_paise:data.refunds,
        net_collections_paise:data.netSales,cancelled_paise:data.cancelledOrderValue,partially_cancelled_paise:data.partiallyCancelledOrderValue??0,
        cashfree_collections_paise:data.cashfreeCollections,pending_cashfree_refunds_paise:data.cashfreePendingRefunds,
        cashfree_payment_exceptions:data.cashfreePaymentExceptions,cashfree_settlements_paise:data.cashfreeSettlements,
        cashfree_settlement_status:data.cashfreeSettlements==null?'Unavailable':'Merchant summaries recorded',
        cashfree_gateway_fee_paise:data.cashfreeSettlementGatewayFees,cashfree_gateway_tax_paise:data.cashfreeSettlementGatewayTaxes,
        cashfree_settlement_fee_paise:data.cashfreeSettlementFees,cashfree_settlement_tax_paise:data.cashfreeSettlementTaxes,
        cashfree_settlement_adjustments_paise:data.cashfreeSettlementAdjustments,
      }]
    }
    default: return adminDataService.resource(type)
  }
}

export default function AdminReports() {
  const {session}=useAuth()
  const {isAdmin}=useAdmin()
  const [from,setFrom]=useState('')
  const [to,setTo]=useState('')
  const run=useMutation({mutationFn:(type:Report)=>rowsFor(type,from,to),onSuccess:(rows,type)=>{
    const fields=[...new Set(rows.flatMap(Object.keys))]
    downloadAdminCsv(`${type}-${new Date().toISOString().slice(0,10)}.csv`,fields,rows.map(row=>fields.map(field=>row[field])))
  }})
  return <>
    <header className="admin-page-header"><div><h1>Reports</h1></div><div className="admin-actions">
      <label className="admin-field">From<input type="date" value={from} onChange={event=>setFrom(event.target.value)}/></label>
      <label className="admin-field">To<input type="date" value={to} onChange={event=>setTo(event.target.value)}/></label>
    </div></header>
    {run.error&&<p role="alert" className="admin-error">{run.error.message}</p>}
    {isAdmin&&hasAdminMfa(session)&&<CatalogContributionReport/>}
    <div className="admin-grid">{reports.filter(([,type])=>isAdmin||['finance','category','performance'].includes(type)).map(([label,type])=>
      <section className="admin-panel" key={type}><header><h2>{label}</h2></header>
        <button className="admin-button" disabled={run.isPending} onClick={()=>run.mutate(type)}>
          <Download/>{run.isPending&&run.variables===type?'Preparing…':'Download'}
        </button>
      </section>)}</div>
  </>
}

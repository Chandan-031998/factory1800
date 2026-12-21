import { useState } from 'react'
import { useMutation, useQuery } from '@tanstack/react-query'
import { Link, useSearchParams } from 'react-router-dom'
import { Download, Search } from 'lucide-react'
import { AdminPagination } from '../../components/admin/AdminPagination'
import { allPages, downloadAdminCsv } from '../../lib/adminTable'
import { formatPrice } from '../../lib/format'
import { adminDataService } from '../../services/adminData'

export default function AdminCustomers() {
  const [search,setSearch]=useState('')
  const [page,setPage]=useState(1)
  const [params,setParams]=useSearchParams()
  const selected=params.get('selected')??''
  const query=useQuery({queryKey:['admin','customers',page,search],queryFn:()=>adminDataService.customersPage(page,search)})
  const detail=useQuery({queryKey:['admin','customer',selected],queryFn:()=>adminDataService.customer(selected),enabled:Boolean(selected)})
  const exportList=useMutation({mutationFn:()=>allPages(next=>adminDataService.customersPage(next,search)),onSuccess:rows=>{
    downloadAdminCsv('customers.csv',['Customer ID','Name','Phone','Registered','Orders','Total purchases (paise)','Marketing consent'],
      rows.map(row=>[row.id,row.full_name,row.phone,row.created_at,row.orders,row.total_purchases,row.marketing_consent]))
  }})
  const rows=query.data?.rows??[]
  const customer=detail.data
  return <>
    <header className="admin-page-header"><div><h1>Customers</h1></div>
      <button className="admin-button" disabled={exportList.isPending} onClick={()=>exportList.mutate()}><Download/>Export filtered customers</button>
    </header>
    <div className="admin-toolbar"><div className="admin-search"><Search/>
      <input aria-label="Search customers" value={search} onChange={event=>{setSearch(event.target.value);setPage(1)}} placeholder="Search customer name, phone or ID"/>
    </div></div>
    {(query.error??detail.error??exportList.error)&&<p className="admin-error" role="alert">{(query.error??detail.error??exportList.error)?.message}</p>}
    <div className="admin-split">
      <div>
        <div className="admin-table-wrap"><table className="admin-table">
          <thead><tr><th>Customer</th><th>Registered</th><th>Orders</th><th>Total purchases</th><th>Marketing</th></tr></thead>
          <tbody>{rows.map(row=><tr key={row.id}>
            <td><button className="admin-button" onClick={()=>setParams({selected:row.id})}>{row.full_name??'Unnamed customer'}</button><small>{row.phone??row.id}</small></td>
            <td>{new Date(row.created_at).toLocaleDateString('en-IN')}</td>
            <td>{row.orders}</td><td>{formatPrice(row.total_purchases/100)}</td><td>{row.marketing_consent?'Opted in':'Not opted in'}</td>
          </tr>)}</tbody>
        </table></div>
        {query.isPending?<p role="status">Loading customer profiles…</p>:!rows.length&&!query.error?<p>No matching customers.</p>:null}
        <AdminPagination page={page} count={query.data?.count??0} change={setPage}/>
      </div>
      {selected&&detail.isPending&&<p role="status">Loading customer…</p>}
      {selected&&customer&&<aside className="admin-panel admin-detail">
        <header><h2>{customer.profile.full_name??'Customer'}</h2><button className="admin-icon-button" aria-label="Close customer" onClick={()=>setParams({})}>×</button></header>
        <dl className="admin-kv"><dt>Account</dt><dd>{customer.account_status}</dd><dt>Phone</dt><dd>{customer.profile.phone??'—'}</dd></dl>
        <h2>Saved addresses</h2>
        {customer.addresses.map(address=><p key={address.id}>{address.label} · {address.recipient_name}, {address.line1}, {address.city}, {address.state} {address.postal_code}</p>)}
        <h2>Order history</h2>
        {customer.orders.map(order=><p key={order.id}>{order.order_number} · {order.status} · {order.payment_method} · {order.payment_status} · {formatPrice(order.total_paise/100)}</p>)}
        <h2>Support cases</h2>
        {customer.tickets.length?customer.tickets.map(ticket=><p key={ticket.id}>{String(ticket.subject)} · {String(ticket.status)}</p>):<p>No support tickets.</p>}
        <h2>Returns</h2>
        {customer.returns.length?customer.returns.map(entry=><p key={entry.id}>
          <Link to={`/admin/returns?selected=${entry.id}`}>{String(entry.status)}</Link> · {new Date(String(entry.created_at)).toLocaleDateString('en-IN')}
        </p>):<p>No return requests.</p>}
      </aside>}
    </div>
  </>
}

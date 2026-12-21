import { useRef, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Link } from 'react-router-dom'
import { useAdmin } from '../../context/AdminContext'
import { useAuth } from '../../context/AuthContext'
import { hasAdminMfa } from '../../lib/adminMfa'
import { formatPrice } from '../../lib/format'
import { newRequestId } from '../../lib/requestId'
import { requireSupabase } from '../../lib/supabase'
import { cashfree, cashfreeAction } from '../../services/cashfree'
import { AdminPagination } from '../../components/admin/AdminPagination'

type Entry={
  id:string;order_number:string;customer:string|null;total_paise:number;state:string;payment_status:string
  merchant_id:string;provider_id:string|null;provider_payment_id:string|null;paid_at:string|null
  received:number;refunded:number;refund_pending:number;exceptions:string[]
  attempts:Array<{provider_payment_id:string;status:string;amount_paise:number;currency:string}>
  refund_requests:Array<{id:string;state:string;amount_paise:number}>
}
type Register={count:number;rows:Entry[];cashfree_collections:number;pending_refunds:number;completed_refunds:number;payment_exceptions:number;
  unknown_order_exceptions:Array<{merchant_id:string;kind:string;recorded_at:string}>}

const filters=['all','pending','paid','failed','expired','refund_pending','partially_refunded','refunded','exception']

export function CashfreePayments() {
  const {isAdmin}=useAdmin()
  const {session}=useAuth()
  const [filter,setFilter]=useState('all')
  const [page,setPage]=useState(1)
  const [selected,setSelected]=useState('')
  const [expanded,setExpanded]=useState(false)
  const client=useQueryClient()
  const enabled=isAdmin&&hasAdminMfa(session)&&expanded
  const payments=useQuery({queryKey:['admin','cashfree',filter,page],enabled,queryFn:async()=>{
    const {data,error}=await requireSupabase().rpc('admin_cashfree_payments',{filter,page})
    if(error)throw new Error(error.message)
    return data as unknown as Register
  }})
  const capabilities=useQuery({queryKey:['cashfree-capabilities'],queryFn:()=>cashfree.capabilities(),enabled,retry:false})
  const refresh=useMutation({mutationFn:(id:string)=>cashfreeAction({action:id?'admin-refresh':'reconcile',id}),
    onSettled:()=>{void client.invalidateQueries({queryKey:['admin','cashfree']});void client.invalidateQueries({queryKey:['admin','resource','payments']})}})
  const settlement=useMutation({
    mutationFn:(range:{from:string;to:string;cursor:string|null})=>
      cashfreeAction<{count:number;next:string|null}>({action:'reconcile-settlements',...range}),
    onSuccess:()=>{void client.invalidateQueries({queryKey:['admin','dashboard']})},
  })
  const request=useRef<{key:string;operation:string}|null>(null)
  const refund=useMutation({mutationFn:(input:{id:string;return_id:string|null;amount_paise:number}|{retry:string})=>{
    if('retry' in input)return cashfreeAction({action:'refund-retry',id:input.retry})
    const key=JSON.stringify(input)
    const operation=request.current?.key===key?request.current.operation:newRequestId()
    request.current={key,operation}
    return cashfreeAction({action:'refund',...input,operation})
  },onSettled:()=>{void client.invalidateQueries({queryKey:['admin','cashfree']});void client.invalidateQueries({queryKey:['admin','resource','payments']})}})
  if(!isAdmin||!hasAdminMfa(session))return null
  const data=payments.data
  const error=payments.error??refresh.error??refund.error??settlement.error
  return <details className="admin-panel" open={expanded} onToggle={event=>setExpanded(event.currentTarget.open)}>
    <summary>Cashfree payments and reconciliation</summary>
    {error&&<p role="alert" className="admin-error">{error.message}</p>}
    {refund.isSuccess&&<p role="status">Cashfree refund status updated.</p>}
    <div className="admin-toolbar">
      <label className="admin-field">Payment filter<select value={filter} onChange={event=>{setFilter(event.target.value);setPage(1)}}>
        {filters.map(item=><option key={item} value={item}>{item==='exception'?'Reconciliation required':item.replaceAll('_',' ')}</option>)}
      </select></label>
      <button className="admin-button" disabled={refresh.isPending} onClick={()=>refresh.mutate('')}>Reconcile a batch</button>
    </div>
    {payments.isPending&&expanded&&<p role="status">Loading Cashfree payments…</p>}
    {data&&<>
      <p>Cashfree collections {formatPrice(data.cashfree_collections/100)} · Completed refunds {formatPrice(data.completed_refunds/100)}
        {' · '}Pending refunds {formatPrice(data.pending_refunds/100)} · Exceptions {data.payment_exceptions}</p>
      <p>Order-level settlements require merchant reconciliation.</p>
      {capabilities.data?.settlements&&<div className="admin-toolbar">
        <button className="admin-button" disabled={settlement.isPending} onClick={()=>{
          const to=new Date()
          const previous=settlement.variables
          const cursor=settlement.data?.next??null
          settlement.mutate(previous&&cursor?{...previous,cursor}:{
            from:new Date(to.getTime()-7*86400000).toISOString(),to:to.toISOString(),cursor:null,
          })
        }}>{settlement.data?.next?'Import next settlement page':'Import last 7 days of merchant settlements'}</button>
        {settlement.data&&<p role="status">{settlement.data.count} settlement summaries updated on this page.</p>}
      </div>}
      {data.unknown_order_exceptions.map(entry=><p key={entry.merchant_id}>{entry.merchant_id} · Unmatched provider order</p>)}
      <div className="admin-table-wrap"><table className="admin-table">
        <thead><tr><th>Order</th><th>Customer</th><th>Status</th><th>Expected</th><th>Received</th><th>Refunded</th><th>Actions</th></tr></thead>
        <tbody>{data.rows.map(entry=><tr key={entry.id}>
          <td><Link to={`/admin/orders/${entry.id}`}>{entry.order_number}</Link></td><td>{entry.customer??'—'}</td>
          <td>{entry.state} · {entry.payment_status}</td><td>{formatPrice(entry.total_paise/100)}</td><td>{formatPrice(entry.received/100)}</td>
          <td>{formatPrice(entry.refunded/100)}{entry.refund_pending>0&&` · Pending ${formatPrice(entry.refund_pending/100)}`}</td>
          <td><button className="admin-button" onClick={()=>setSelected(selected===entry.id?'':entry.id)}>Details</button>
            <button className="admin-button" disabled={refresh.isPending} onClick={()=>refresh.mutate(entry.id)}>Refresh payment status</button></td>
        </tr>)}</tbody>
      </table></div>
      <AdminPagination page={page} count={data.count} change={setPage} size={25}/>
      {data.rows.filter(entry=>entry.id===selected).map(entry=><section key={entry.id} className="admin-assignment-card">
        <h3>{entry.order_number}</h3>
        <p>Cashfree order {entry.merchant_id} · {entry.provider_id??'Provider reference pending'}</p>
        <p>Payment {entry.provider_payment_id??'Pending'}{entry.paid_at&&` · ${new Date(entry.paid_at).toLocaleString('en-IN')}`}</p>
        {entry.exceptions.map((exception,index)=><p key={index} className="admin-error">{exception.replaceAll('_',' ')}</p>)}
        {entry.attempts.map(attempt=><p key={attempt.provider_payment_id}>{attempt.provider_payment_id} · {attempt.status} · {attempt.currency} {attempt.amount_paise/100}</p>)}
        {entry.refund_requests.map(row=><p key={row.id}>Refund · {row.state} · {formatPrice(row.amount_paise/100)}
          {row.state==='requested'&&capabilities.data?.refunds&&<button className="admin-button" disabled={refund.isPending}
            onClick={()=>refund.mutate({retry:row.id})}>Retry existing refund</button>}
        </p>)}
        {capabilities.data?.refunds&&entry.state==='paid'&&!entry.refund_requests.some(row=>row.state==='requested')&&<form className="admin-form" onSubmit={event=>{
          event.preventDefault()
          const fields=new FormData(event.currentTarget)
          refund.mutate({id:entry.id,return_id:String(fields.get('case')??'').trim()||null,
            amount_paise:Math.round(Number(fields.get('amount'))*100)})
        }}>
          <label className="admin-field">Completed return ID<input name="case" placeholder="Leave blank for full unshipped cancellation"/></label>
          <label className="admin-field">Refund amount (₹)<input name="amount" type="number" step=".01" min=".01" required/></label>
          <label className="admin-check full"><input type="checkbox" required/>Authorize this sandbox refund</label>
          <button className="admin-button primary" disabled={refund.isPending}>Request Cashfree refund</button>
        </form>}
      </section>)}
    </>}
  </details>
}

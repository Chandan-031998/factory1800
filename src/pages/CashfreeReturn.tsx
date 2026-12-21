import { useRef } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Link, useSearchParams } from 'react-router-dom'
import { useAuth } from '../context/AuthContext'
import { usePageMeta } from '../hooks/usePageMeta'
import { formatPrice } from '../lib/format'
import { cashfree, openCashfree } from '../services/cashfree'

export default function CashfreeReturn() {
  const [search]=useSearchParams()
  const candidate=search.get('id')??''
  const id=/^[a-f\d]{8}-(?:[a-f\d]{4}-){3}[a-f\d]{12}$/i.test(candidate)?candidate:''
  const {user}=useAuth()
  const client=useQueryClient()
  const key=['cashfree-order',user?.id,id]
  const locked=useRef(false)
  const checkedReturn=useRef('')
  const returned=search.get('returned')==='1'
  const order=useQuery({queryKey:key,queryFn:async()=>{
    const status=await cashfree.status(id)
    if(returned&&status.state==='pending'&&checkedReturn.current!==id){
      checkedReturn.current=id
      return cashfree.refresh(id).catch(()=>status)
    }
    return status
  },enabled:Boolean(id&&user),retry:false,
    refetchInterval:query=>query.state.data?.state==='pending'?10000:false})
  const update=useMutation({mutationFn:(action:'refresh'|'cancel')=>cashfree[action](id),onSuccess:data=>client.setQueryData(key,data)})
  const pay=useMutation({mutationFn:async()=>{
    if(locked.current)return
    locked.current=true
    try{await openCashfree(await cashfree.resume(id))}
    finally{locked.current=false;void order.refetch()}
  }})
  usePageMeta('Payment status','Check your Factory1800 payment.',{noindex:true})
  const state=order.data
  const expired=state&&Date.parse(state.expires_at)<=order.dataUpdatedAt
  const title=!state?'Payment status':state.state==='paid'?'Payment verified':state.state==='expired'?'Payment window closed':
    state.state==='exception'?'Payment under review':state.state==='cancelled_refunded'?'Order cancelled and refunded':
      expired?'Checking payment expiry':state.attempt_status==='FAILED'?'Payment attempt failed':'Awaiting payment'
  return <main className="page-shell checkout-complete">
    <h1>{title}</h1>
    {!id&&<p role="alert">Payment order unavailable.</p>}
    {id&&order.isPending&&<p role="status">Loading your order…</p>}
    {(order.error||update.error||pay.error)&&<p role="alert">{(order.error??update.error??pay.error)?.message}</p>}
    {state&&<>
      <p>{state.order_number} · {formatPrice(state.amount_paise/100)}</p>
      {state.state==='pending'&&<p>Your order will be confirmed after Cashfree verifies payment.</p>}
      <div className="account-item-actions">
        {state.state==='pending'&&!expired&&<button className="button button--primary" disabled={pay.isPending||update.isPending}
          onClick={()=>pay.mutate()}>{pay.isPending?'Opening Cashfree…':state.attempt_status?'Retry payment':'Open Cashfree Checkout'}</button>}
        {(state.state==='pending'||state.state==='exception')&&<button className="button button--outline"
          disabled={update.isPending||pay.isPending} onClick={()=>update.mutate('refresh')}>Check payment status</button>}
        {state.state==='pending'&&<button className="text-link" disabled={update.isPending||pay.isPending} onClick={()=>{
          if(window.confirm('Cancel this unpaid order if Cashfree confirms that payment did not complete?'))update.mutate('cancel')
        }}>Cancel unpaid order</button>}
        <Link className="text-link" to={`/account/orders/${state.id}`}>Order details</Link>
      </div>
    </>}
    <Link className="text-link" to="/account?tab=orders">View my orders</Link>
  </main>
}

import { useState } from 'react'
import { useMutation, useQuery } from '@tanstack/react-query'
import { catalogVendors } from '../../../services/catalogVendors'
import { formatPrice } from '../../../lib/format'
import { VendorTable } from './shared'

const costs = [
  ['shipping','Shipping'],['marketing','Marketing'],['packaging','Packaging'],['processing','Payment processing'],
  ['internal_supply','Internal product cost'],['other','Other expenses'],
] as const

export function CatalogOrderExpenses({id}:{id:string}) {
  const [basis,setBasis]=useState<'estimated'|'actual'>('estimated')
  const query=useQuery({queryKey:['admin','catalog-order-expenses',id],queryFn:()=>catalogVendors.expenses(id),retry:false})
  const row=query.data?.find(item=>item.basis===basis)
  const mutation=useMutation({
    mutationFn:(form:FormData)=>catalogVendors.saveExpenses(id,basis,Object.fromEntries(costs.map(([key])=>[key,Math.round(Number(form.get(key))*100)]))),
    onSuccess:()=>query.refetch(),
  })
  return <details className="admin-assignment-card">
    <summary>Order expenses</summary>
    {query.isPending&&<p role="status">Loading expenses…</p>}
    {(query.error||mutation.error)&&<p className="admin-error" role="alert">{(query.error??mutation.error)?.message}</p>}
    {mutation.isSuccess&&<p role="status">Expense breakdown saved.</p>}
    {query.data&&<form key={`${basis}-${row?.updated_at??'new'}`} className="admin-form" onSubmit={event=>{
      event.preventDefault()
      mutation.mutate(new FormData(event.currentTarget))
    }}>
      <label className="admin-field full">Expense basis<select value={basis} onChange={event=>{
        setBasis(event.target.value==='actual'?'actual':'estimated')
        mutation.reset()
      }}><option value="estimated">Estimated</option><option value="actual">Actual</option></select></label>
      {costs.map(([key,label])=><label key={key} className="admin-field">{label} (₹)<input name={key} type="number" step=".01" min="0" max="21474836.47"
        defaultValue={row?row[`${key}_paise`]/100:undefined} required/></label>)}
      <button className="admin-button primary" disabled={mutation.isPending}>Save {basis} expenses</button>
    </form>}
  </details>
}

const lines = [
  ['sales','Sales before discounts and tax'],['discounts','Discounts'],['vendor_supply','Vendor supply cost'],
  ['refund_losses','Recorded refunds'],...costs,['contribution','Contribution margin'],['pending_settlements','Outstanding vendor settlements across all periods'],
] as const

export function CatalogContributionReport() {
  const report=useMutation({
    mutationFn:(form:FormData)=>catalogVendors.contribution(String(form.get('from')),String(form.get('to')),String(form.get('basis'))),
  })
  return <section className="admin-panel admin-vendor-panel">
    <h2>Contribution margin</h2>
    <form className="admin-form" onSubmit={event=>{event.preventDefault();report.mutate(new FormData(event.currentTarget))}}>
      <label className="admin-field">From<input type="date" name="from" required/></label>
      <label className="admin-field">To<input type="date" name="to" required/></label>
      <label className="admin-field">Cost basis<select name="basis"><option value="estimated">Estimated</option><option value="actual">Actual</option></select></label>
      <button className="admin-button primary" disabled={report.isPending}>Run report</button>
    </form>
    {report.error&&<p role="alert" className="admin-error">{report.error.message}</p>}
    {report.data&&<><p>Expense records available for {report.data.costed_orders} of {report.data.orders} paid orders.</p>
      <VendorTable columns={['Metric','Amount']}>{lines.map(([key,label])=><tr key={key}><td>{label}</td>
        <td>{report.data?.[key]==null?'Awaiting complete costs':formatPrice(report.data[key]/100)}</td>
      </tr>)}</VendorTable>
    </>}
  </section>
}

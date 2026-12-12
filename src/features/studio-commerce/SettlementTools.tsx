import { useState } from 'react'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { ErrorText } from '../studio-management/shared'
import { dateLabel, money, paise } from '../studio-management/format'
import { useTask } from '../studio-management/useTask'
import { readField } from '../studio-manufacturing/format'
import type { Settlement } from '../studio-manufacturing/api'
import { manufacturingKey } from '../studio-manufacturing/api'
import { commerceKey, studioCommerce } from './api'

export function SettlementTools({settlement,admin}:{settlement:Settlement;admin:boolean}) {
  const extra=useQuery({queryKey:[...commerceKey,'settlement',settlement.id,admin],queryFn:()=>studioCommerce.settlementExtras(settlement.id),retry:false})
  const {busy,error,run}=useTask()
  const [edit,setEdit]=useState<string>()
  const client=useQueryClient()
  return <div className="studio-commerce-money-link">
    <button className="admin-button" type="button" disabled={busy}
      onClick={()=>void run(()=>studioCommerce.document('settlement',settlement.id,settlement.id))}>Download settlement statement</button>
    {extra.data?.adjustments?.length ? <ul className="studio-management-history">{extra.data.adjustments.map(item=><li key={item.id}>
      Adjustment · {money(item.amount_paise)} · {item.reference} · {dateLabel(item.recorded_at,true)}<p>{item.reason}</p>
    </li>)}</ul> : null}
    {admin&&settlement.payments.map(payment=>{
      const proof=extra.data?.proofs?.[payment.id]
      return <details key={payment.id}><summary>Payment proof or correction · {payment.reference}</summary>
        {proof?<button className="text-link" type="button" disabled={busy} onClick={()=>void run(()=>studioCommerce.openProof(proof))}>Download payment proof</button>:
        <form className="studio-management-form" onSubmit={event=>{
          event.preventDefault()
          const file=new FormData(event.currentTarget).get('proof')
          void run(async()=>{
            if (!(file instanceof File)||!file.size||file.size>10485760||!['application/pdf','image/jpeg','image/png','image/webp'].includes(file.type)) {
              throw new Error('Select a PDF, JPEG, PNG or WebP file up to 10 MB.')
            }
            await studioCommerce.uploadProof(payment.id,file);await extra.refetch()
          })
        }}><label>Payment proof<input name="proof" type="file" accept="application/pdf,image/jpeg,image/png,image/webp" required/></label>
          <button type="submit" className="admin-button" disabled={busy}>Upload proof</button></form>}
        {edit===payment.id?<form className="studio-management-form" onSubmit={event=>{
          event.preventDefault()
          const fields=new FormData(event.currentTarget)
          void run(async()=>{
            await studioCommerce.settlementAdjust(payment.id,paise(readField(fields,'amount')),readField(fields,'reference'),readField(fields,'reason'))
            setEdit(undefined)
            await Promise.all([extra.refetch(),client.invalidateQueries({queryKey:manufacturingKey}),client.invalidateQueries({queryKey:commerceKey})])
          })
        }}><label>Amount to reverse (₹)<input name="amount" type="number" min=".01" max={payment.amount_paise/100} step=".01" required/></label>
          <label>Adjustment reference<input name="reference" maxLength={160} required/></label>
          <label>Reason<textarea name="reason" maxLength={2000} required/></label>
          <button className="admin-button" type="submit" disabled={busy}>Record adjustment</button>
        </form>:<button className="text-link" type="button" onClick={()=>setEdit(payment.id)}>Reverse all or part of this entry</button>}
      </details>
    })}
    <ErrorText error={error}/>
  </div>
}

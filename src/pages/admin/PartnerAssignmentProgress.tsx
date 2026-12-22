import {useQuery} from '@tanstack/react-query'
import {logistics} from '../../services/logistics'
import {fulfilmentLabel} from '../../services/coreFulfilment'

const moment=(value:string)=>new Date(value).toLocaleString('en-IN')
const milestone=new Set(['picked_up','in_transit','out_for_delivery'])

export function PartnerAssignmentProgress({shipment}:{shipment:string}) {
  const progress=useQuery({queryKey:['admin','partner-assignment-history',shipment],
    queryFn:()=>logistics.assignmentHistory(shipment),refetchInterval:15_000,retry:false})
  if(progress.error)return <p role="alert" className="admin-error">{progress.error.message}</p>
  if(progress.isPending)return <p role="status">Loading partner response…</p>
  if(!progress.data?.length)return <p>Staff-managed assignment history.</p>
  const current=progress.data[0]
  const latest=current.updates.find(update=>milestone.has(update.action))
  return <section className="admin-assignment-card">
    <h4>Delivery partner response</h4>
    <p>{current.partner} · <strong>{current.response==='new'?'Awaiting response':current.response}</strong> · Updated {moment(current.updated_at)}</p>
    {current.decline_reason&&<p>Decline reason {current.decline_reason}</p>}
    {current.availability&&<p>Pickup {current.availability}{current.pickup_at&&` · ${moment(current.pickup_at)}`}</p>}
    {current.pickup_acknowledged_at&&<p>Collection acknowledged by partner at {moment(current.pickup_acknowledged_at)}. Verify physical handover separately.</p>}
    {latest&&<p>Latest partner milestone · {fulfilmentLabel(latest.action)} · {moment(latest.occurred_at)}</p>}
    <details>
      <summary>Assignment history</summary>
      {progress.data.map(assignment=><section key={assignment.id}>
        <h5>{assignment.partner} · {assignment.superseded_at?'Previous assignment':'Latest assignment'}</h5>
        <p>Assigned {moment(assignment.assigned_at)}{assignment.assigned_by&&` · Staff ${assignment.assigned_by}`}</p>
        {assignment.instructions&&<p>Instructions {assignment.instructions}</p>}
        {assignment.updates.map(update=><p key={update.operation}>
          {fulfilmentLabel(update.action)} · {moment(update.occurred_at)} · Partner account {update.actor}
          {update.request.details.note&&` · ${update.request.details.note}`}
        </p>)}
      </section>)}
    </details>
  </section>
}

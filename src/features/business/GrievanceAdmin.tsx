import { useEffect, useState, type FormEvent } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { requireSupabase } from '../../lib/supabase'
import type { Database } from '../../types/database.types'
import { grievanceDate } from './grievance'
import './business.css'

type Complaint = Database['public']['Tables']['grievance_complaints']['Row']
const transitions: Record<string,string[]> = {
  Submitted: ['Acknowledged'],
  Acknowledged: ['Under Review','Awaiting Customer Response','Resolved'],
  'Under Review': ['Awaiting Customer Response','Resolved'],
  'Awaiting Customer Response': ['Under Review','Resolved'],
  Resolved: ['Under Review','Closed'],
  Closed: [],
}

export default function GrievanceAdmin() {
  const [page, setPage] = useState(0)
  const [search, setSearch] = useState('')
  const [searchDraft, setSearchDraft] = useState('')
  const [now, setNow] = useState(() => Date.now())
  useEffect(() => {
    const timer = setInterval(() => setNow(Date.now()), 30_000)
    return () => clearInterval(timer)
  }, [])
  const access = useQuery({ queryKey:['grievance-admin-access'], queryFn:async () => {
    const { data,error } = await requireSupabase().rpc('can_manage_grievances')
    if (error) throw error
    return data
  }, retry:false })
  const queue = useQuery({ queryKey:['grievance-queue',page,search], enabled:access.data === true, refetchInterval:30_000,
    queryFn:async () => {
      let query = requireSupabase().from('grievance_complaints').select('*',{ count:'exact' }).order('created_at',{ ascending:false })
      if (search) query = query.eq('reference',search)
      const { data,error,count } = await query.range(page*25,page*25+24)
      if (error) throw error
      return { rows:data,count:count ?? 0 }
    } })
  const overdue = useQuery({ queryKey:['grievance-overdue'], enabled:access.data === true, refetchInterval:30_000,
    queryFn:async () => {
      const date = new Date().toISOString()
      const { count,error } = await requireSupabase().from('grievance_complaints').select('id',{ count:'exact',head:true })
        .or(`and(acknowledged_at.is.null,acknowledgement_due.lt.${date}),and(resolved_at.is.null,resolution_due.lt.${date})`)
      if (error) throw error
      return count ?? 0
    } })
  if (access.isPending) return <p role="status">Checking grievance access…</p>
  if (!access.data) return <p role="alert">Grievance access requires an authorised administrator with MFA.</p>
  return <><header className="admin-page-header"><div><h1>Grievance Complaints</h1><p>Review complaint records, deadlines and communication history.</p></div></header>
    <section className="admin-panel">
      {Boolean(overdue.data) && <p className="admin-error" role="alert">{overdue.data} complaint(s) have an overdue action.</p>}
      {overdue.isError && <p role="alert">Overdue counts are unavailable.</p>}
      <form className="business-actions" onSubmit={event => { event.preventDefault(); setSearch(searchDraft.trim().toUpperCase()); setPage(0) }}>
        <label className="admin-field">Complaint reference<input value={searchDraft} onChange={event => setSearchDraft(event.target.value)}/></label>
        <button className="admin-button" type="submit">Search</button>
        <button className="admin-button" type="button" onClick={() => {setSearch(''); setSearchDraft(''); setPage(0)}}>Clear</button>
      </form>
      {queue.isPending && <p role="status">Loading complaints…</p>}
      {queue.isError && <p role="alert">{queue.error.message}</p>}
      {queue.data?.rows.length === 0 && <p>No complaints found.</p>}
      {queue.data?.rows.map(item => <ComplaintCard key={item.id} complaint={item} now={now}/>)}
      <div className="business-actions"><button className="admin-button" disabled={!page} onClick={() => setPage(page-1)}>Previous page</button>
        <button className="admin-button" disabled={(page+1)*25 >= (queue.data?.count ?? 0)} onClick={() => setPage(page+1)}>Next page</button></div>
    </section></>
}

function ComplaintCard({ complaint, now }: { complaint: Complaint; now: number }) {
  const client = useQueryClient()
  const [open, setOpen] = useState(false)
  const [fileError, setFileError] = useState('')
  const { id,status } = complaint
  const history = useQuery({ queryKey:['grievance-history',id], enabled:open, queryFn:async () => {
    const { data,error } = await requireSupabase().from('grievance_history').select('*').eq('complaint_id',id).order('id')
    if (error) throw error
    return data
  } })
  const update = useMutation({ mutationFn:async (data:FormData) => {
    const { error } = await requireSupabase().rpc('grievance_update',{
      target:id, next_status:String(data.get('status')), note:String(data.get('note')), expected_status:status,
    })
    if (error) throw error
  }, onSuccess:() => {
    void client.invalidateQueries({ queryKey:['grievance-queue'] })
    void client.invalidateQueries({ queryKey:['grievance-overdue'] })
    void client.invalidateQueries({ queryKey:['grievance-history',id] })
  } })
  async function submit(event:FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const form = event.currentTarget
    try { await update.mutateAsync(new FormData(form)); form.reset() } catch { /* Mutation exposes the error. */ }
  }
  async function download(path: string, name: string) {
    setFileError('')
    const { data,error } = await requireSupabase().storage.from('grievance-evidence').download(path)
    if (error) { setFileError('This supporting document is unavailable.'); return }
    const url = URL.createObjectURL(data)
    const link = document.createElement('a')
    link.href = url; link.download = name; link.click()
    setTimeout(() => URL.revokeObjectURL(url),500)
  }
  const alert = (due:string, done:string|null) => {
    const deadline = Date.parse(due)
    if (done) return Date.parse(done) > deadline ? ' · Recorded late' : ''
    return now > deadline ? ' · Overdue' : ''
  }
  const ackAlert = alert(complaint.acknowledgement_due,complaint.acknowledged_at)
  const resolutionAlert = alert(complaint.resolution_due,complaint.resolved_at)
  const attachments = Array.isArray(complaint.attachments) ? complaint.attachments.flatMap(file =>
    file && typeof file === 'object' && !Array.isArray(file) && typeof file.path === 'string' && typeof file.name === 'string'
      ? [{ path:file.path,name:file.name }] : []) : []
  return <details className="business-ticket" onToggle={event => setOpen(event.currentTarget.open)}>
    <summary><strong>{complaint.reference}</strong> · {complaint.category} · {status}{(ackAlert || resolutionAlert) && ' · Deadline alert'}</summary>
    <p>{complaint.name} · <a href={`mailto:${complaint.email}`}>{complaint.email}</a> · <a href={`tel:${complaint.mobile}`}>{complaint.mobile}</a></p>
    {complaint.order_reference && <p>Order {complaint.order_reference}</p>}
    <p className="business-copy">{complaint.description}</p>
    <p>Received {grievanceDate(complaint.created_at)} IST</p>
    <p>Acknowledgement due {grievanceDate(complaint.acknowledgement_due)} IST{ackAlert}</p>
    <p>Resolution due {grievanceDate(complaint.resolution_due)} IST{resolutionAlert}</p>
    {attachments.length > 0 && <div className="business-actions">{attachments.map(file =>
      <button className="admin-button" key={file.path} onClick={() => void download(file.path,file.name)}>Download {file.name}</button>)}</div>}
    {fileError && <p role="alert">{fileError}</p>}
    {status === 'Submitted' && <p><a href={`mailto:${complaint.email}?subject=${encodeURIComponent(`Complaint ${complaint.reference}`)}`}>
      Contact the customer to acknowledge receipt</a>, then record the acknowledgement below.</p>}
    <form key={status} onSubmit={submit} className="business-form-grid">
      <label className="admin-field">Status<select name="status" defaultValue={status}>
        {[status,...(transitions[status] ?? [])].map(value => <option key={value}>{value}</option>)}
      </select></label>
      <label className="admin-field">Internal staff note<textarea name="note" rows={2} maxLength={3000}/></label>
      <button className="admin-button primary" disabled={update.isPending}>Record update</button>
      {update.error && <p role="alert">{update.error.message}</p>}
    </form>
    {history.isError && <p role="alert">Complaint history is unavailable.</p>}
    {history.data && <><h3>Internal history</h3><ul>{history.data.map(event => <li key={event.id}>
      {grievanceDate(event.created_at)} IST · {event.status}{event.note && ` · ${event.note}`}
    </li>)}</ul></>}
  </details>
}

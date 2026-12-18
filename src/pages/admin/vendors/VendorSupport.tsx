import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Link, useNavigate, useSearchParams } from 'react-router-dom'
import { support, supportBase, supportKey, type RelatedCandidate } from '../../../services/vendorSupport'
import { VendorPicker } from './SupplierInvoices'
import { vendorDate, vendorPage } from './format'
import { supportFileError, useSupportUpload } from './supportFiles'
import { VendorEmpty, VendorHeading, VendorLoading, VendorPager, VendorRefresh, VendorStatusBadge, VendorTable } from './shared'

const statusLabels = {
  open:'Open', in_progress:'In progress', awaiting_vendor:'Awaiting Vendor', resolved:'Resolved', closed:'Closed', unread:'Unread',
} as const
function RelatedPicker({ vendor, kind, selected, select }: {
  vendor: string; kind: string; selected: RelatedCandidate | null; select: (record: RelatedCandidate | null) => void
}) {
  const [search,setSearch] = useState('')
  const [page,setPage] = useState(1)
  const candidates = useQuery({
    queryKey:[...supportKey,'related',vendor,kind,search,page],
    queryFn:()=>support.candidates(vendor,kind,search,page),retry:false,
  })
  const rows = candidates.data?.rows ?? []
  const options = selected && !rows.some(row=>row.id===selected.id) ? [selected,...rows] : rows
  return <>
    <label className="admin-field">Find related record<input type="search" maxLength={120} value={search}
      onChange={event=>{setSearch(event.target.value);setPage(1)}} placeholder="Reference, name or UUID" /></label>
    <label className="admin-field">Record<select value={selected?.id ?? ''} required
      onChange={event=>select(options.find(row=>row.id===event.target.value) ?? null)}>
      <option value="">Choose a record</option>
      {options.map(row=><option key={row.id} value={row.id}>
        {row.reference && row.reference!==row.label ? `${row.label} · ${row.reference}` : row.label}
      </option>)}
    </select></label>
    {candidates.isLoading && <p role="status">Loading records…</p>}
    {candidates.isError && <p role="alert" className="admin-error">{candidates.error.message}</p>}
    {candidates.data && !rows.length && <p>No related records match this search.</p>}
    {candidates.data && <div className="full"><VendorPager page={page} total={candidates.data.count} change={setPage} /></div>}
  </>
}

function NewSupportTicket() {
  const [params] = useSearchParams()
  const [vendor,setVendor] = useState(params.get('vendor') ?? '')
  const [kind,setKind] = useState('')
  const [related,setRelated] = useState<RelatedCandidate | null>(null)
  const [files,setFiles] = useState<File[]>([])
  const client = useQueryClient()
  const navigate = useNavigate()
  const config = useQuery({queryKey:[...supportKey,'config'],queryFn:support.config,retry:false})
  const { send,progress } = useSupportUpload()
  const create = useMutation({
    async mutationFn(form: FormData) {
      if (!config.data || !vendor) throw new Error('Choose a vendor and load the support categories.')
      if (kind && !related) throw new Error('Choose a related record.')
      const field = (name: string) => String(form.get(name) ?? '').trim()
      return send({target:null,supplier:vendor,operation:'create',revision:0,files,config:config.data,
        fields:{subject:field('subject'),description:field('description'),category:field('category'),priority:field('priority'),
          related_kind:kind,related_id:related?.id ?? ''}})
    },
    onSuccess: async ticket => {
      await client.invalidateQueries({queryKey:supportKey})
      navigate(`${supportBase}/${ticket.id}`,{replace:true})
    },
  })
  const fileError = config.data && supportFileError(files,config.data)
  return <>
    <VendorHeading title="New Vendor Ticket"><Link className="admin-button" to={supportBase}>Vendor Support</Link></VendorHeading>
    {config.isLoading && <VendorLoading/>}
    {config.isError && <p className="admin-error" role="alert">{config.error.message}</p>}
    {config.data && <section className="admin-panel admin-vendor-panel">
      <form className="admin-form" onSubmit={event => {event.preventDefault();if (!fileError) create.mutate(new FormData(event.currentTarget))}}>
        <VendorPicker value={vendor} onChange={value=>{setVendor(value);setRelated(null)}}/>
        <label className="admin-field full">Subject<input name="subject" required minLength={3} maxLength={160}/></label>
        <label className="admin-field">Category<select name="category" defaultValue="" required><option value="" disabled>Choose category</option>
          {Object.entries(config.data.categories).map(([key,label]) => <option key={key} value={key}>{label}</option>)}</select></label>
        <label className="admin-field">Priority<select name="priority" defaultValue="normal">
          {config.data.priorities.map(value => <option key={value}>{value}</option>)}</select></label>
        <label className="admin-field full">Description<textarea name="description" required maxLength={4000} rows={6}/></label>
        <label className="admin-field">Related business record<select value={kind} disabled={!vendor} onChange={event => {setKind(event.target.value);setRelated(null)}}>
          <option value="">None</option>{Object.entries(config.data.related_types).map(([key,label]) => <option key={key} value={key}>{label}</option>)}
        </select></label>
        {kind && vendor && <RelatedPicker key={`${vendor}:${kind}`} vendor={vendor} kind={kind} selected={related} select={setRelated} />}
        <label className="admin-field full">Supporting attachments<input type="file" multiple accept={config.data.attachment_mime_types.join(',')}
          onChange={event => setFiles(Array.from(event.target.files ?? []))}/><small>Up to {config.data.attachment_max_count} files, 5 MiB each.</small></label>
        {fileError && <p className="admin-error full" role="alert">{fileError}</p>}
        {create.isError && <p className="admin-error full" role="alert">{create.error.message}</p>}
        {progress && <p className="full" role="status">{progress}</p>}
        <div className="admin-vendor-actions full">
          <button type="submit" className="admin-button primary" disabled={!vendor || (Boolean(kind) && !related) || !!fileError || create.isPending}>Submit Ticket</button>
        </div>
      </form>
    </section>}
  </>
}

function SupportQueue() {
  const [params,setParams] = useSearchParams()
  const page = vendorPage(params.get('page'))
  const supplier = params.get('vendor') ?? ''
  const filters = { supplier:supplier || null,search:params.get('q') ?? '',category_filter:params.get('category'),
    priority_filter:params.get('priority'),status_filter:params.get('status'),from_day:params.get('from'),through_day:params.get('to'),page_number:page }
  const config = useQuery({queryKey:[...supportKey,'config'],queryFn:support.config,retry:false})
  const validDates = !filters.from_day || !filters.through_day || filters.from_day <= filters.through_day
  const query = useQuery({queryKey:[...supportKey,'list',filters],queryFn:() => support.list(filters),enabled:validDates,retry:false,refetchInterval:30_000})
  function filter(key: string,value: string) {
    setParams(previous => {
      const next = new URLSearchParams(previous)
      if (key !== 'page') next.delete('page')
      if (value) next.set(key,value)
      else next.delete(key)
      return next
    },{replace:true})
  }
  const summary = query.data?.summary

  return <>
    <VendorHeading title="Vendor Support"><div className="admin-vendor-actions">
      <Link className="admin-button primary" to={`${supportBase}/new${supplier ? `?vendor=${supplier}` : ''}`}>New Ticket</Link>
      <VendorRefresh refresh={() => void query.refetch()} fetching={query.isFetching || !validDates}/>
    </div></VendorHeading>
    {summary && <section className="admin-panel admin-vendor-panel" aria-label="Support summary"><dl className="supplier-invoice-totals">
      <div><dt>Total tickets</dt><dd>{summary.total}</dd></div>
      {Object.entries(statusLabels).map(([key,label]) => <div key={key}><dt>{label}</dt><dd>{summary[key as keyof typeof statusLabels]}</dd></div>)}
      <div><dt>Urgent</dt><dd>{summary.urgent}</dd></div>
    </dl></section>}
    <section className="admin-panel admin-vendor-panel" aria-label="Support filters"><div className="admin-form">
      <VendorPicker value={supplier} onChange={value => filter('vendor',value)}/>
      <label className="admin-field">Ticket reference or subject<input type="search" maxLength={120} value={filters.search} onChange={event => filter('q',event.target.value)}/></label>
      <label className="admin-field">Ticket status<select value={filters.status_filter ?? ''} onChange={event => filter('status',event.target.value)}>
        <option value="">All statuses</option>{Object.entries(statusLabels).map(([key,label]) => <option key={key} value={key}>{label}</option>)}
      </select></label>
      <label className="admin-field">Category<select value={filters.category_filter ?? ''} onChange={event => filter('category',event.target.value)}>
        <option value="">All categories</option>{Object.entries(config.data?.categories ?? {}).map(([key,label]) => <option key={key} value={key}>{label}</option>)}</select></label>
      <label className="admin-field">Priority<select value={filters.priority_filter ?? ''} onChange={event => filter('priority',event.target.value)}>
        <option value="">All priorities</option>{config.data?.priorities.map(key => <option key={key}>{key}</option>)}</select></label>
      <label className="admin-field">Opened from<input type="date" value={filters.from_day ?? ''} onChange={event => filter('from',event.target.value)}/></label>
      <label className="admin-field">Opened through<input type="date" value={filters.through_day ?? ''} onChange={event => filter('to',event.target.value)}/></label>
    </div></section>
    {!validDates && <p className="admin-error" role="alert">The end date must be on or after the start date.</p>}
    {config.isError && <p className="admin-error" role="alert">{config.error.message}</p>}
    {query.isLoading && <VendorLoading/>}
    {query.isError && <p className="admin-error" role="alert">{query.error.message}</p>}
    {query.data && <section className="admin-panel" aria-label="Vendor support tickets">
      {query.data.rows.length ? <VendorTable columns={['Ticket','Vendor','Category','Priority','Status','Opened','Last activity','Actions']}>
        {query.data.rows.map(row => <tr key={row.id}><td>{row.reference}<div>{row.subject}</div>{row.unread && <strong>Unread</strong>}</td>
          <td>{row.store_name}</td><td>{config.data?.categories[row.category] ?? row.category}</td><td><VendorStatusBadge status={row.priority}/></td>
          <td><VendorStatusBadge status={row.status}/></td><td>{vendorDate(row.created_at)}</td><td>{vendorDate(row.updated_at)}</td>
          <td><Link className="admin-button" to={`${supportBase}/${row.id}`}>View Conversation</Link></td></tr>)}
      </VendorTable> : <VendorEmpty>No support tickets match the filters.</VendorEmpty>}
      <VendorPager page={page} total={query.data.count} change={value => filter('page',String(value))}/>
    </section>}
  </>
}

export default function VendorSupport({create = false}: {create?: boolean}) {
  return create ? <NewSupportTicket/> : <SupportQueue/>
}

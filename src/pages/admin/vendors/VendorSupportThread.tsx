import { useEffect, useRef, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Link, useParams } from 'react-router-dom'
import { adminRelatedLink, support, supportBase, supportKey, type SupportAttachment, type SupportConfig, type SupportMessage, type TicketDetail } from '../../../services/vendorSupport'
import { invoiceOperationId } from './invoiceAmounts'
import { supportFileError, useSupportUpload } from './supportFiles'
import { VendorDialog, VendorEmpty, VendorHeading, VendorLoading, VendorRefresh, VendorStatusBadge, VendorTable } from './shared'

const time = new Intl.DateTimeFormat('en-IN',{dateStyle:'medium',timeStyle:'short',timeZone:'Asia/Kolkata'})
const roleNames = { admin:'Factory1800 Admin',vendor:'Vendor',legacy:'Legacy participant' }
const formatState = (state: string) => state.replaceAll('_',' ')

function AttachmentPreview({ ticket, attachment, close }: { ticket: string; attachment: SupportAttachment; close: () => void }) {
  const query = useQuery({queryKey:[...supportKey,'preview',ticket,attachment.id],queryFn:() => support.sign(ticket,attachment.id,false),
    retry:false,gcTime:0,staleTime:0,refetchOnWindowFocus:false})
  return <VendorDialog title={attachment.filename} close={close} wide>
    {query.isLoading && <VendorLoading/>}
    {query.isError && <p className="admin-error" role="alert">{query.error.message}</p>}
    {query.data && <img className="support-image-preview" src={query.data.signed_url} alt={attachment.filename} referrerPolicy="no-referrer"/>}
    <div className="admin-vendor-actions"><VendorRefresh refresh={() => void query.refetch()} fetching={query.isFetching}/>
      <button className="admin-button" type="button" onClick={close}>Close preview</button></div>
  </VendorDialog>
}

function Attachments({ ticket, files }: { ticket: string; files: SupportAttachment[] }) {
  const [preview,setPreview] = useState<SupportAttachment | null>(null)
  const download = useMutation({mutationFn: async (file: SupportAttachment) => {
    const response = await support.sign(ticket,file.id,true)
    const link = document.createElement('a')
    link.href = response.signed_url
    link.referrerPolicy = 'no-referrer'
    link.click()
  }})
  if (!files.length) return null
  return <div className="support-attachments">
    {files.map(file => <div className="admin-vendor-actions" key={file.id}>
      <span>{file.filename} · {new Intl.NumberFormat('en-IN').format(file.size_bytes)} bytes</span>
      {file.mime_type.startsWith('image/') && <button type="button" className="admin-button" onClick={() => setPreview(file)}
        aria-label={`Preview ${file.filename}`}>Preview</button>}
      <button type="button" className="admin-button" disabled={download.isPending} onClick={() => download.mutate(file)}
        aria-label={`Download ${file.filename}`}>Download</button>
    </div>)}
    {download.isError && <p className="admin-error" role="alert">{download.error.message}</p>}
    {preview && <AttachmentPreview ticket={ticket} attachment={preview} close={() => setPreview(null)}/>}
  </div>
}

function ReplyComposer({ data, config }: { data: TicketDetail; config: SupportConfig }) {
  const [body,setBody] = useState('')
  const [files,setFiles] = useState<File[]>([])
  const inputRef = useRef<HTMLInputElement>(null)
  const client = useQueryClient()
  const { send,progress } = useSupportUpload()
  const { ticket } = data
  const fileError = supportFileError(files,config)
  const reply = useMutation({
    mutationFn: () => send({target:ticket.id,supplier:ticket.vendor_id,operation:'reply',revision:ticket.revision,fields:{body:body.trim()},files,config}),
    onSuccess: async () => {
      setBody('')
      setFiles([])
      if (inputRef.current) inputRef.current.value = ''
      await client.invalidateQueries({queryKey:supportKey})
    },
  })
  return <section className="admin-panel admin-vendor-panel">
    <header><h2>Reply to Vendor</h2></header>
    <form className="admin-form" onSubmit={event => {event.preventDefault();if (!fileError && body.trim()) reply.mutate()}}>
      <label className="admin-field full">Reply<textarea required maxLength={4000} rows={5} value={body} disabled={reply.isPending}
        onChange={event => setBody(event.target.value)}/></label>
      <label className="admin-field full">Reply attachments<input ref={inputRef} type="file" multiple disabled={reply.isPending}
        accept={config.attachment_mime_types.join(',')} onChange={event => setFiles(Array.from(event.target.files ?? []))}/>
        <small>Up to {config.attachment_max_count} files, 5 MiB each.</small></label>
      {fileError && <p className="admin-error full" role="alert">{fileError}</p>}
      {reply.isError && <p className="admin-error full" role="alert">{reply.error.message}</p>}
      {progress && <p className="full" role="status">{progress}</p>}
      <div className="admin-vendor-actions full"><button className="admin-button primary" disabled={reply.isPending || !body.trim() || !!fileError}>Send Reply</button></div>
    </form>
  </section>
}

function TicketUpdate({ data, config, operation, close }: { data: TicketDetail; config: SupportConfig;
  operation: 'status'|'priority'; close: () => void }) {
  const client = useQueryClient()
  const [snapshot] = useState(data.ticket)
  const [value,setValue] = useState('')
  const attempt = useRef<{ body: string; key: string } | null>(null)
  const title = operation === 'status' ? 'Change Ticket Status' : 'Change Ticket Priority'
  const required = operation === 'status' && ['resolved','closed','open'].includes(value)
  const update = useMutation({
    async mutationFn(reason: string) {
      const payload = {[operation]:value,reason}
      const input = JSON.stringify(payload)
      if (attempt.current?.body !== input) attempt.current = {body:input,key:invoiceOperationId()}
      return support.command(snapshot.id,snapshot.vendor_id,operation,snapshot.revision,attempt.current.key,payload)
    },
    onSuccess: async () => {await client.invalidateQueries({queryKey:supportKey});close()},
  })
  const options = operation === 'status' ? data.actions.statuses : config.priorities.filter(priority => priority !== snapshot.priority)
  return <VendorDialog title={title} close={close} busy={update.isPending}>
    <form className="admin-form" onSubmit={event => {event.preventDefault();update.mutate(String(new FormData(event.currentTarget).get('reason') ?? '').trim())}}>
      <label className="admin-field full">{operation === 'status' ? 'Next status' : 'New priority'}<select required value={value} onChange={event => setValue(event.target.value)}>
        <option value="">Choose an option</option>{options.map(option => <option value={option} key={option}>{formatState(option)}</option>)}
      </select></label>
      <label className="admin-field full">{value === 'resolved' ? 'Resolution note' : 'Reason'}<textarea name="reason" required={required} maxLength={2000}/></label>
      {update.isError && <p className="admin-error full" role="alert">{update.error.message}</p>}
      <button type="submit" className="admin-button primary" disabled={!value || update.isPending}>Save {operation}</button>
    </form>
  </VendorDialog>
}

function Conversation({ id }: { id: string }) {
  const client = useQueryClient()
  const [earlier,setEarlier] = useState<SupportMessage[]>([])
  const [cursor,setCursor] = useState<string | null>(null)
  const [loadedEarlier,setLoadedEarlier] = useState(false)
  const [operation,setOperation] = useState<'status'|'priority'|null>(null)
  const viewed = useRef<number | null>(null)
  const query = useQuery({queryKey:[...supportKey,'detail',id],queryFn:() => support.detail(id),retry:false,refetchInterval:30_000})
  const config = useQuery({queryKey:[...supportKey,'config'],queryFn:support.config,retry:false})
  const older = useMutation({
    mutationFn:(before: string) => support.detail(id,before),
    onSuccess: data => {
      setEarlier(messages => [...data.messages,...messages])
      setCursor(data.next_before)
      setLoadedEarlier(true)
    },
  })
  const ticket = query.data?.ticket
  useEffect(() => {
    if (!ticket?.unread || viewed.current === ticket.revision || document.visibilityState !== 'visible') return
    viewed.current = ticket.revision
    void support.markRead(id,ticket.revision)
      .then(() => client.invalidateQueries({queryKey:[...supportKey,'list']}))
      .catch(() => {viewed.current = null})
  },[id,ticket,client])

  if (query.isLoading) return <VendorLoading/>
  if (query.isError) return <><Link to={supportBase}>Vendor Support</Link><p className="admin-error" role="alert">{query.error.message}</p></>
  const data = query.data
  if (!data || !ticket) return null
  const next = loadedEarlier ? cursor : data.next_before
  const messages = [...new Map([...earlier,...data.messages].map(message => [message.id,message])).values()]
  const related = ticket.related && adminRelatedLink(ticket.related,ticket.vendor_id)

  return <>
    <VendorHeading title={ticket.subject} detail={`${ticket.reference} · ${ticket.store_name}`}>
      <div className="admin-vendor-actions">
        <Link className="admin-button" to={supportBase}>Vendor Support</Link>
        <VendorRefresh refresh={() => void query.refetch()} fetching={query.isFetching}/>
      </div>
    </VendorHeading>
    <section className="admin-panel admin-vendor-panel">
      <header><h2>Ticket details</h2><VendorStatusBadge status={ticket.status}/></header>
      <dl className="admin-kv"><dt>Vendor</dt><dd><Link to={`/admin/vendors/${ticket.vendor_id}`}>{ticket.store_name}</Link></dd>
        <dt>Category</dt><dd>{config.data?.categories[ticket.category] ?? ticket.category}</dd>
        <dt>Priority</dt><dd><VendorStatusBadge status={ticket.priority}/></dd>
        {related && ticket.related && <><dt>Related record</dt><dd><Link to={related}>{config.data?.related_types[ticket.related.kind] ?? ticket.related.kind}</Link></dd></>}
      </dl>
      <div className="admin-vendor-actions">
        {config.data && data.actions.statuses.length > 0 && <button type="button" className="admin-button" onClick={() => setOperation('status')}>Change Ticket Status</button>}
        {config.data && data.actions.priority && <button type="button" className="admin-button" onClick={() => setOperation('priority')}>Change Ticket Priority</button>}
      </div>
    </section>
    <section className="admin-panel admin-vendor-panel">
      <header><h2>Conversation</h2></header>
      <article className={`support-message support-message-${ticket.origin}`}><header><strong>{roleNames[ticket.origin]}</strong>
        <time dateTime={ticket.created_at}>{time.format(new Date(ticket.created_at))}</time></header>
        <p>{ticket.description}</p><Attachments ticket={id} files={ticket.attachments}/>
      </article>
      {next && <button type="button" className="admin-button" disabled={older.isPending} onClick={() => older.mutate(next)}>Load earlier replies</button>}
      {older.isError && <p className="admin-error" role="alert">{older.error.message}</p>}
      {messages.map(message => <article key={message.id} className={`support-message support-message-${message.author_role}`}>
        <header><strong>{roleNames[message.author_role]}</strong><time dateTime={message.created_at}>{time.format(new Date(message.created_at))}</time></header>
        <p>{message.body}</p><Attachments ticket={id} files={message.attachments}/>
        {message.legacy_attachment && <small>Legacy attachment on record. Verify its archive separately.</small>}
      </article>)}
    </section>
    {config.isError && <p className="admin-error" role="alert">{config.error.message}</p>}
    {config.data && data.actions.reply && <ReplyComposer data={data} config={config.data}/>}
    {!data.actions.reply && <VendorEmpty>Reopen this ticket to send another reply.</VendorEmpty>}
    <section className="admin-panel admin-vendor-panel"><header><h2>Status and resolution history</h2></header>
      {data.history.length ? <VendorTable columns={['Action','Date','Status','Priority','Reason']}>
        {data.history.map(event => <tr key={event.id}><td>{formatState(event.action.replace(/^vendor\.support_/,''))}</td>
          <td>{time.format(new Date(event.created_at))}</td><td>{event.status ? <VendorStatusBadge status={event.status}/> : '—'}</td>
          <td>{event.priority || '—'}</td><td className="admin-vendor-breakable">{event.reason || '—'}</td></tr>)}
      </VendorTable> : <VendorEmpty>No status changes are on record.</VendorEmpty>}
    </section>
    {operation && config.data && <TicketUpdate data={data} config={config.data} operation={operation} close={() => setOperation(null)}/>}
  </>
}

export default function VendorSupportThread() {
  const { id = '' } = useParams()
  return /^[a-f\d]{8}-(?:[a-f\d]{4}-){3}[a-f\d]{12}$/i.test(id) ? <Conversation key={id} id={id}/> : <VendorEmpty>Ticket unavailable.</VendorEmpty>
}

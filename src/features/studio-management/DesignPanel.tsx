import { useQuery } from '@tanstack/react-query'
import { commerceKey, studioCommerce } from '../studio-commerce/api'
import { useState, type FormEvent } from 'react'
import { removeWorkflowFile, studioManagement, uploadWorkflowFile, type Design, type WorkflowStatus } from './api'
import { AdminSection, ErrorText, Status } from './shared'
import { dateLabel } from './format'
import { useTask } from './useTask'
import { WorkflowFiles } from './Conversation'

const designStates = ['quotation_accepted','design_preparation','awaiting_design_approval','design_revision_requested','design_approved','awaiting_payment']

export function DesignPanel({ request, status, designs, admin, categoryId, refresh }: {
  request: string; status: WorkflowStatus; designs: Design[]; admin: boolean; categoryId?:string|null; refresh: () => Promise<unknown>
}) {
  const [selected, select] = useState('')
  const [newDesign, setNewDesign] = useState(false)
  const [requested, setRequested] = useState<'approve_design' | 'request_design_changes' | 'send_design' | 'send_specification' | null>(null)
  const [upload, setUpload] = useState('')
  const { busy, error, run } = useTask()
  const draft = designs.find((design) => design.status === 'draft')
  const canEdit = admin && designStates.includes(status)
  const requirements=useQuery({queryKey:[...commerceKey,'settings'],queryFn:()=>studioCommerce.settings(),
    enabled:canEdit&&Boolean(categoryId),retry:false})
  const canSendSpecification=requirements.data?.categories?.some(category=>category.id===categoryId&&category.design_review_mode==='specification')
  const visible = designs.filter((design) => design.status !== 'discarded')
  const design = visible.find((item) => item.id === selected) ?? visible[0]

  async function save(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const fields = new FormData(event.currentTarget)
    const result = await studioManagement.action(request, 'save_design', {
      id: newDesign ? null : design?.id ?? null, description: String(fields.get('description') ?? ''),
    })
    await refresh()
    if (result.id) select(result.id)
    setNewDesign(false)
  }
  async function addFiles(files: File[]) {
    if (!design) return
    try {
      for (const [index, file] of files.entries()) {
        setUpload(`Uploading preview ${index+1} of ${files.length}…`)
        await uploadWorkflowFile(request, design.id, 'design', file)
      }
    } finally { setUpload(''); await refresh() }
  }
  return <AdminSection title="Design approvals" actions={canEdit && !draft && !newDesign &&
    <button type="button" className="admin-button primary" onClick={() => {setNewDesign(true); setRequested(null)}}>New design version</button>}>
    {newDesign && <form className="studio-management-form" onSubmit={(event) => void run(() => save(event))}>
      <label>Design description<textarea name="description" maxLength={4000} required /></label>
      <div className="studio-management-actions"><button className="admin-button primary" type="submit" disabled={busy}>Save draft design</button>
        <button className="admin-button" type="button" onClick={() => setNewDesign(false)}>Cancel</button></div>
    </form>}
    {!design && !newDesign && <p>{admin ? 'No designs prepared for this request.' : 'No design previews have been sent yet.'}</p>}
    {design && !newDesign && <>
      <label className="studio-management-select">Design version<select value={design.id} onChange={(event) => {select(event.target.value);setRequested(null)}}>
        {visible.map((item) => <option key={item.id} value={item.id}>Version {item.version} · {item.status.replaceAll('_',' ')}</option>)}
      </select></label>
      <p><Status value={design.status}/>{design.sent_at && <> · Sent {dateLabel(design.sent_at, true)}</>}</p>
      {canEdit && design.status === 'draft' ? <form className="studio-management-form" key={design.id} onSubmit={(event) => void run(() => save(event))}>
        <label>Design description<textarea name="description" maxLength={4000} defaultValue={design.description} required/></label>
        <button type="submit" className="admin-button" disabled={busy}>Save description</button>
      </form> : <p className="studio-preserve-lines">{design.description}</p>}
      {design.approval && <div className="studio-decision"><p>{design.approval.decision === 'approved' ? 'Approved' : 'Changes requested'} by the customer on {dateLabel(design.approval.decided_at,true)}.</p>
        {design.approval.feedback && <p className="studio-preserve-lines">{design.approval.feedback}</p>}</div>}
      <WorkflowFiles files={design.files} preview disabled={busy} remove={canEdit && design.status==='draft' ? (file) => void run(async () => {
        await removeWorkflowFile(request,file); await refresh()
      }) : undefined}/>
      {canEdit && design.status === 'draft' && <div className="studio-management-form">
        <label>Design previews and reference documents<input type="file" multiple accept="image/jpeg,image/png,image/webp,application/pdf" disabled={busy}
          onChange={(event) => {const files = [...(event.target.files ?? [])];event.target.value='';if (files.length) void run(() => addFiles(files))}}/></label>
        <div className="studio-management-actions">
          <button className="admin-button primary" type="button" disabled={busy || !design.files.some((file) => file.uploaded !== false && file.mime_type.startsWith('image/'))}
            onClick={() => setRequested('send_design')}>Send design</button>
          {canSendSpecification&&<button type="button" className="admin-button" disabled={busy}
            onClick={()=>setRequested('send_specification')}>Send written specification</button>}
          {design.files.length === 0 && <button className="admin-button" type="button" disabled={busy} onClick={() => void run(async () => {
            await studioManagement.action(request,'discard_design',{ id: design.id }); await refresh()
          })}>Discard draft</button>}
        </div>
      </div>}
      {!admin && design.status === 'sent' && status === 'awaiting_design_approval' && <div className="studio-management-actions">
        <button className="admin-button primary" type="button" onClick={() => setRequested('approve_design')}>Approve version {design.version}</button>
        <button className="admin-button" type="button" onClick={() => setRequested('request_design_changes')}>Request design changes</button>
      </div>}
      {requested && <form className="studio-management-form studio-decision" onSubmit={(event) => {
        event.preventDefault()
        const note = String(new FormData(event.currentTarget).get('note') ?? '')
        void run(async () => {
          if(requested==='send_specification')await studioCommerce.sendSpecification(request,design.id)
          else await studioManagement.action(request,requested,{id:design.id,note})
          await refresh();setRequested(null)
        })
      }}>
        <p>Confirm {requested.replaceAll('_',' ')} for version {design.version}.</p>
        {requested==='request_design_changes' && <label>Changes to make<textarea name="note" maxLength={4000} required/></label>}
        <div className="studio-management-actions"><button className="admin-button primary" type="submit" disabled={busy}>Confirm</button>
          <button className="admin-button" type="button" onClick={() => setRequested(null)}>Cancel</button></div>
      </form>}
    </>}
    {upload && <p role="status">{upload}</p>}
    <ErrorText error={error}/>
  </AdminSection>
}

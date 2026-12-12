import { useState, type FormEvent } from 'react'
import { useQuery } from '@tanstack/react-query'
import { useAuth } from '../../context/AuthContext'
import { managementKey, removeWorkflowFile, studioManagement, uploadWorkflowFile, workflowFileUrl, type StudioMessage, type WorkflowFile, type WorkflowStatus } from './api'
import { AdminSection, ErrorText } from './shared'
import { dateLabel } from './format'
import { useTask } from './useTask'

export function WorkflowFiles({ files, preview, remove, disabled }: {
  files: WorkflowFile[]; preview?: boolean; remove?: (file: WorkflowFile) => void; disabled?: boolean
}) {
  return files.length > 0 && <ul className="studio-workflow-files">{files.map((file) => <WorkflowFileRow key={file.id} file={file}
    preview={preview && file.mime_type.startsWith('image/')} remove={remove} disabled={disabled}/>)}</ul>
}
function WorkflowFileRow({ file, preview, remove, disabled }: {
  file: WorkflowFile; preview?: boolean; remove?: (file: WorkflowFile) => void; disabled?: boolean
}) {
  const { user } = useAuth()
  const { busy, error, run } = useTask()
  const image = useQuery({
    queryKey: [...managementKey, 'file', user?.id, file.id],
    queryFn: () => workflowFileUrl(file),
    enabled: Boolean(preview && file.uploaded !== false && user),
    gcTime: 60_000, staleTime: 40_000, retry: false,
  })
  return <li>
    {image.data && <img src={image.data} alt={file.filename} referrerPolicy="no-referrer" loading="lazy"/>}
    {file.uploaded === false ? <span>{file.filename} · Upload incomplete</span> :
      <button type="button" className="text-link" disabled={busy || disabled} onClick={() => void run(async () => {
        const link = document.createElement('a')
        link.href = await workflowFileUrl(file, true)
        link.rel = 'noopener noreferrer'
        link.click()
      })}>{file.filename}</button>}
    {remove && <button type="button" className="admin-button" aria-label={`Remove ${file.filename}`} disabled={disabled}
      onClick={() => remove(file)}>Remove</button>}
    <ErrorText error={error ?? image.error}/>
  </li>
}
export function Conversation({ request, status, messages, refresh }: {
  request: string; status: WorkflowStatus; messages: StudioMessage[]; refresh: () => Promise<unknown>
}) {
  const [text, setText] = useState('')
  const [draft, setDraft] = useState<{ id: string; files: WorkflowFile[] }>()
  const [progress, setProgress] = useState('')
  const { busy, error, run } = useTask()
  const canWrite = !['draft','rejected','completed','cancelled','closed'].includes(status)
  const unread = messages.filter((message) => message.unread).length
  async function openDraft() {
    const result = await studioManagement.action<{ id: string; files: WorkflowFile[] }>(request, 'message_draft')
    setDraft(result)
    return result
  }
  async function upload(files: File[]) {
    const current = draft ?? await openDraft()
    try {
      for (const [index, file] of files.entries()) {
        setProgress(`Uploading attachment ${index+1} of ${files.length}…`)
        const uploaded = await uploadWorkflowFile(request, current.id, 'message', file)
        setDraft(previous => previous && { ...previous, files: [...previous.files, uploaded] })
      }
    } finally { setProgress('') }
  }
  function send(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    void run(async () => {
      const current = draft ?? await openDraft()
      await studioManagement.action(request, 'message_send', { id: current.id, note: text })
      setDraft(undefined)
      setText('')
      await refresh()
    })
  }
  return <AdminSection title="Customer communication" actions={unread > 0 && <button type="button" className="admin-button" disabled={busy}
    onClick={() => void run(async () => { await studioManagement.action(request, 'mark_read'); await refresh() })}>Mark {unread} unread as read</button>}>
    {!messages.length && <p>No messages yet.</p>}
    <ol className="studio-message-list">{messages.map((message) => <li key={message.id} className={message.unread ? 'studio-message-unread' : ''}>
      <div className="studio-message-meta"><strong>{message.mine ? 'You' : message.sender_kind === 'admin' ? 'Factory1800 team' : 'Customer'}</strong>
        <span>{dateLabel(message.published_at, true)}{message.unread ? ' · Unread' : message.mine && message.read_by_recipient ? ' · Read' : ''}</span></div>
      {message.body && <p className="studio-preserve-lines">{message.body}</p>}<WorkflowFiles files={message.files}/>
    </li>)}</ol>
    {canWrite && <>
      {!draft && <button type="button" className="admin-button" disabled={busy} onClick={() => void run(openDraft)}>Write a message</button>}
      {draft && <form className="studio-management-form" onSubmit={send}>
        <label>Message<textarea value={text} maxLength={6000} onChange={(event) => setText(event.target.value)}/></label>
        <label>Attachments<input type="file" multiple accept="image/jpeg,image/png,image/webp,application/pdf" disabled={busy}
          onChange={(event) => { const files = [...(event.target.files ?? [])]; event.target.value = ''; if (files.length) void run(() => upload(files)) }}/></label>
        <WorkflowFiles files={draft.files} disabled={busy} remove={(file) => void run(async () => {
          await removeWorkflowFile(request, file)
          setDraft(current => current && { ...current, files: current.files.filter(({ id }) => id !== file.id) })
        })}/>
        <button type="submit" className="admin-button primary" disabled={busy || (!text.trim() && !draft.files.length)}>Send message</button>
      </form>}
    </>}
    {progress && <p role="status">{progress}</p>}
    <ErrorText error={error}/>
  </AdminSection>
}

import { useState, type FormEvent } from 'react'
import { requireSupabase } from '../../lib/supabase'
import { useBusiness } from './settings'

import { grievanceCategories, grievanceDate } from './grievance'

type Receipt = {
  reference: string; name: string; email: string; mobile: string; order_reference: string | null; category: string
  description: string; created_at: string; acknowledgement_due: string; resolution_due: string; attachments: string[]
}

export function GrievanceForm() {
  const { identity } = useBusiness()
  const [receipt, setReceipt] = useState<Receipt>()
  const [status, setStatus] = useState('')
  const [busy, setBusy] = useState(false)

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const form = event.currentTarget
    const data = new FormData(form)
    const files = data.getAll('attachments').filter((item): item is File => item instanceof File && item.size > 0)
    if (files.length > 2 || files.some(file => file.size > 5 * 1024 * 1024 || !['image/jpeg','image/png','application/pdf'].includes(file.type))) {
      setStatus('Attach up to two JPEG, PNG or PDF files, each up to 5 MB.')
      return
    }
    setBusy(true)
    setStatus('')
    try {
      const { data: copy, error } = await requireSupabase().functions.invoke<Receipt>('submit-grievance', { body: data })
      if (error || !copy) {
        const response = (error as { context?: Response } | null)?.context
        const result = await response?.json().catch(() => null)
        throw new Error(result?.error ?? 'The complaint could not be recorded. Please try again.')
      }
      setReceipt(copy)
      form.reset()
    } catch (error) {
      setStatus(error instanceof Error ? error.message : 'The complaint could not be recorded.')
    } finally { setBusy(false) }
  }

  if (receipt) {
    const lines = [
      ['Reference', receipt.reference], ['Received', grievanceDate(receipt.created_at)],
      ['Acknowledgement due (IST)', grievanceDate(receipt.acknowledgement_due)],
      ['Resolution due (IST)', grievanceDate(receipt.resolution_due)],
      ['Name', receipt.name], ['Email', receipt.email], ['Mobile', receipt.mobile],
      ['Order ID', receipt.order_reference], ['Category', receipt.category],
      ['Description', receipt.description], ['Supporting documents', receipt.attachments.join(', ')],
    ].filter(([, value]) => value)
    const download = () => {
      const text = [identity.brand_name, identity.legal_name, 'Recorded complaint', ...lines.map(([label, value]) => `${label}: ${value}`)].join('\n')
      const url = URL.createObjectURL(new Blob([text], { type: 'text/plain;charset=utf-8' }))
      const link = document.createElement('a')
      link.href = url
      link.download = `${receipt.reference}.txt`
      link.click()
      setTimeout(() => URL.revokeObjectURL(url), 500)
    }
    return <section aria-live="polite"><h2>Complaint recorded</h2>
      <dl className="business-details">{lines.map(([label, value]) => <div key={label}><dt>{label}</dt><dd>{value}</dd></div>)}</dl>
      <div className="business-actions"><button className="button button--primary" onClick={download}>Download complaint copy</button>
        <button className="button button--outline" onClick={() => setReceipt(undefined)}>Submit another complaint</button></div>
    </section>
  }

  return <section><h2>Submit a complaint</h2><form onSubmit={submit}>
    <label>Customer name<input name="name" autoComplete="name" required minLength={2} maxLength={160}/></label>
    <label>Email<input name="email" type="email" autoComplete="email" required maxLength={254}/></label>
    <label>Mobile number<input name="mobile" type="tel" autoComplete="tel" required maxLength={24}/></label>
    <label>Order ID (optional)<input name="order_reference" maxLength={100}/></label>
    <label>Complaint category<select name="category" required defaultValue=""><option value="">Choose a category</option>
      {grievanceCategories.map(category => <option key={category}>{category}</option>)}</select></label>
    <label>Description<textarea name="description" required minLength={10} maxLength={6000} rows={6}/></label>
    <label>Supporting documents (optional)<input name="attachments" type="file" multiple accept="image/jpeg,image/png,application/pdf"/>
      <small>Up to two JPEG, PNG or PDF files, 5 MB each. Remove identity and payment details before uploading.</small></label>
    <button className="button button--primary" disabled={busy}>{busy ? 'Submitting…' : 'Submit complaint'}</button>
    {status && <p role="alert">{status}</p>}
  </form></section>
}

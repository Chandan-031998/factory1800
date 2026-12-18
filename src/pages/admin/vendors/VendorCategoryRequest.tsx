import { useRef, useState } from 'react'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { Link, useParams } from 'react-router-dom'
import { vendorQueryKey, type EvidenceAction, type ReviewedDocument } from '../../../services/vendorAdmin'
import { vendorVerification, type CategoryAction, type CategoryRequestDetail } from '../../../services/vendorVerification'
import { vendorDate, vendorDocumentState, vendorFileMetadata } from './format'
import { DocumentDialog, ReviewDialog } from './VendorProfile'
import { VendorDialog, VendorEmpty, VendorHeading, VendorLoading, VendorRefresh, VendorStatusBadge, VendorTable } from './shared'

function newRequestId() {
  if (typeof crypto.randomUUID === 'function') return crypto.randomUUID()
  const bytes = crypto.getRandomValues(new Uint8Array(16))
  bytes[6] = (bytes[6] & 15) | 64
  bytes[8] = (bytes[8] & 63) | 128
  const hex = Array.from(bytes, byte => byte.toString(16).padStart(2, '0')).join('')
  return [hex.slice(0, 8), hex.slice(8, 12), hex.slice(12, 16), hex.slice(16, 20), hex.slice(20)].join('-')
}

const labels: Record<CategoryAction, string> = {
  start: 'Start review',
  corrections: 'Request corrections',
  approve: 'Approve category',
  reject: 'Reject category',
}

function DecisionDialog({ request, action, close }: { request: CategoryRequestDetail; action: CategoryAction; close: () => void }) {
  const client = useQueryClient()
  const [snapshot] = useState(request)
  const [reason, setReason] = useState('')
  const [saving, setSaving] = useState(false)
  const [error, setError] = useState('')
  const retry = useRef<{ reason: string; key: string } | null>(null)
  const required = action === 'reject' || action === 'corrections'

  async function save() {
    const note = reason.trim()
    if (required && !note) return
    const previous = retry.current
    const key = previous?.reason === note ? previous.key : newRequestId()
    retry.current = { reason: note, key }
    setSaving(true)
    setError('')
    try {
      await vendorVerification.decide(snapshot, action, note, key)
      await client.invalidateQueries({ queryKey: vendorQueryKey })
      close()
    } catch (problem) {
      setError(problem instanceof Error ? problem.message : 'The decision could not be saved.')
      setSaving(false)
    }
  }

  return <VendorDialog title={labels[action]} close={close} busy={saving}>
    <form onSubmit={event => { event.preventDefault(); void save() }}>
      <label className="admin-field">Reason {required ? '(required)' : '(optional)'}
        <textarea value={reason} maxLength={2000} required={required} onChange={event => setReason(event.target.value)} disabled={saving} />
      </label>
      {error && <p className="admin-error" role="alert">{error}</p>}
      <div className="admin-vendor-actions">
        <button type="button" className="admin-button" onClick={close} disabled={saving}>Cancel</button>
        <button type="submit" className="admin-button primary" disabled={saving || (required && !reason.trim())}>
          {saving ? 'Saving…' : labels[action]}
        </button>
      </div>
    </form>
  </VendorDialog>
}

export default function VendorCategoryRequest() {
  const { id = '' } = useParams()
  const [action, setAction] = useState<CategoryAction | null>(null)
  const [preview, setPreview] = useState<ReviewedDocument | null>(null)
  const [review, setReview] = useState<{ operation: EvidenceAction; evidence: string; expiryRequired?: boolean } | null>(null)
  const valid = /^[a-f\d]{8}-(?:[a-f\d]{4}-){3}[a-f\d]{12}$/i.test(id)
  const request = useQuery({
    queryKey: [...vendorQueryKey, 'category-request', id], queryFn: () => vendorVerification.request(id), enabled: valid, retry: false,
  })
  const data = request.data
  const latest = data?.versions[0]
  const canReviewEvidence = data?.vendor_status === 'approved' && (data.state === 'under_review' || data.state === 'approved')

  return <>
    <VendorHeading title={data ? `Category request ${data.reference}` : 'Category request'}>
      <div className="admin-vendor-actions">
        <Link className="admin-button" to="/admin/vendors/categories">All category requests</Link>
        {valid && <VendorRefresh refresh={() => void request.refetch()} fetching={request.isFetching} />}
      </div>
    </VendorHeading>
    {!valid && <VendorEmpty>Request ID is invalid.</VendorEmpty>}
    {request.isLoading && <VendorLoading />}
    {request.isError && <p className="admin-error" role="alert">{request.error.message}</p>}
    {data && <>
      <section className="admin-panel admin-vendor-panel">
        <header><h2>{data.category.name}</h2><VendorStatusBadge status={data.state} /></header>
        {data.category.parent_name && <p>{data.category.parent_name}</p>}
        <p><Link to={`/admin/vendors/${data.vendor_id}`}>{data.vendor_name}</Link> <VendorStatusBadge status={data.vendor_status} /></p>
        <dl className="admin-kv admin-vendor-breakable">
          <dt>Approved categories</dt><dd>{data.approved_categories.map(category => category.name).join(', ') || '—'}</dd>
          <dt>Submitted</dt><dd>{vendorDate(data.submitted_at)}</dd>
          <dt>Reason</dt><dd>{latest?.reason || '—'}</dd>
          {latest?.examples && <><dt>Product or business examples</dt><dd>{latest.examples}</dd></>}
          {data.previous_request && <><dt>Previous request</dt><dd><Link to={`/admin/vendors/categories/${data.previous_request}`}>View previous application</Link></dd></>}
        </dl>
        <div className="admin-vendor-actions">{data.allowed_actions.map(operation =>
          <button key={operation} type="button" className={`admin-button ${operation === 'start' || operation === 'approve' ? 'primary' : ''}`}
            disabled={operation === 'approve' && data.checklist.blockers.length > 0} onClick={() => setAction(operation)}>{labels[operation]}</button>)}</div>
      </section>
      <section className="admin-panel admin-vendor-panel">
        <header><h2>Evidence requirements</h2>
          <Link className="admin-button" to="/admin/categories">Catalogue category rules</Link></header>
        {data.category.parent_name && <p>The checklist includes inherited requirements from parent categories.</p>}
        {data.checklist.blockers.length > 0 && <div className="admin-notice"><strong>Outstanding checks</strong>
          <ul className="admin-vendor-requirements">{data.checklist.blockers.map(blocker => <li key={blocker}>{blocker}</li>)}</ul>
        </div>}
        {data.checklist.requirements.length ? <VendorTable columns={['Type', 'Current evidence', 'Verification state', 'Expiry', 'Expiry required']}>
          {data.checklist.requirements.map(item => <tr key={item.document_type}>
            <td>{item.document_type}</td><td>{item.filename || '—'}</td><td><VendorStatusBadge status={item.state} /></td>
            <td>{vendorDate(item.expires_on)}</td><td>{item.expiry_required ? 'Yes' : 'No'}</td>
          </tr>)}
        </VendorTable> : <VendorEmpty>No category-specific documents are required.</VendorEmpty>}
      </section>
      <section className="admin-panel admin-vendor-panel">
        <header><h2>Supporting documents</h2></header>
        {data.documents.length ? <VendorTable columns={['Document', 'Verification', 'Validity', 'Review actions']}>
          {data.documents.map(document => {
            const expiryMissing = document.status === 'verified' && document.expiry_required && !document.expires_on
            return <tr key={document.id}>
              <td>{document.filename}<div>{document.document_type} · {document.category_request_id ? 'Category request' : 'Account'}</div>
                <div>{vendorFileMetadata(document.mime_type, document.size_bytes)}</div></td>
              <td><VendorStatusBadge status={vendorDocumentState(document.status, document.expires_on)} />
                <div>{document.review_note}</div></td>
              <td><div>Uploaded {vendorDate(document.created_at)}</div><div>Valid until {vendorDate(document.expires_on ?? null)}</div></td>
              <td><div className="admin-vendor-actions">
                {document.preview_available
                  ? <button type="button" className="admin-button" onClick={() => setPreview(document)}>Preview or download</button>
                  : <span>Private file unavailable</span>}
                {canReviewEvidence && document.preview_available && !document.replaced_by && (document.status === 'pending' || expiryMissing) &&
                  <button type="button" className="admin-button" onClick={() => setReview({
                    evidence: document.id, operation: 'verify_document', expiryRequired: document.expiry_required,
                  })}>{expiryMissing ? 'Record expiry' : 'Verify'}</button>}
                {canReviewEvidence && !document.replaced_by && document.status !== 'rejected' &&
                  <button type="button" className="admin-button" onClick={() => setReview({ evidence: document.id, operation: 'replace_document' })}>Request replacement</button>}
                <Link to={`/admin/vendors/${data.vendor_id}?tab=documents#document-${document.id}`}>Document history</Link>
              </div></td>
            </tr>
          })}
        </VendorTable> : <VendorEmpty>No supporting evidence was uploaded.</VendorEmpty>}
      </section>
      <section className="admin-panel admin-vendor-panel">
        <header><h2>Submission versions</h2></header>
        <VendorTable columns={['Version', 'Submitted', 'Reason', 'Examples', 'Evidence']}>
          {data.versions.map(version => <tr key={version.version}><td>{version.version}</td><td>{vendorDate(version.submitted_at)}</td>
            <td className="admin-vendor-breakable">{version.reason}</td><td className="admin-vendor-breakable">{version.examples || '—'}</td>
            <td>{version.document_ids.map(document => <div key={document}>
              <Link to={`/admin/vendors/${data.vendor_id}?tab=documents#document-${document}`}>{data.documents.find(item => item.id === document)?.filename || document}</Link>
            </div>)}
            {version.checklist.requirements.map(rule => <div key={rule.document_type}>{rule.document_type} <VendorStatusBadge status={rule.state} /></div>)}</td></tr>)}
        </VendorTable>
      </section>
      <section className="admin-panel admin-vendor-panel">
        <header><h2>Decision history</h2></header>
        <VendorTable columns={['Status', 'Version', 'Date', 'Actor', 'Reason']}>
          {data.events.map(event => <tr key={event.id}><td><VendorStatusBadge status={event.state} /></td><td>{event.version}</td>
            <td>{new Date(event.created_at).toLocaleString('en-IN', { timeZone: 'Asia/Kolkata' })}</td>
            <td className="admin-vendor-breakable">{event.actor_id || '—'}</td><td className="admin-vendor-breakable">{event.reason || '—'}</td></tr>)}
        </VendorTable>
      </section>
    </>}
    {data && action && <DecisionDialog request={data} action={action} close={() => setAction(null)} />}
    {data && review && <ReviewDialog vendor={data.vendor_id} action={review} close={() => setReview(null)} />}
    {preview && <DocumentDialog document={preview} close={() => setPreview(null)} />}
  </>
}

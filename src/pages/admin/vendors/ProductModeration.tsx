import { useState } from 'react'
import { useMutation, useQueryClient } from '@tanstack/react-query'
import { vendorQueryKey } from '../../../services/vendorAdmin'
import { correctionLabels, reviewActions, vendorDatasets, type CorrectionTopic, type ReviewAction } from '../../../services/vendorDatasets'
import { VendorDialog } from './shared'

export function ProductReviewDialog({ product, updatedAt, action, close }: {
  product: string; updatedAt: string; action: ReviewAction; close: () => void
}) {
  const client = useQueryClient()
  const [note, setNote] = useState('')
  const [confirmed, setConfirmed] = useState(false)
  const [topics, setTopics] = useState<CorrectionTopic[]>([])
  const review = useMutation({
    mutationFn: () => vendorDatasets.review(product, action, note, topics, updatedAt),
    onSuccess: async () => {
      await client.invalidateQueries({ queryKey: vendorQueryKey })
      close()
    },
  })
  const approve = action === 'approve'
  const corrections = action === 'corrections'
  return <VendorDialog title={reviewActions[action]} close={close} busy={review.isPending}>
    <form onSubmit={event => { event.preventDefault(); review.mutate() }}>
      {corrections && <fieldset className="admin-dataset-corrections"><legend>What should the vendor correct?</legend>
        {(Object.keys(correctionLabels) as CorrectionTopic[]).map(topic =>
          <label className="admin-check" key={topic}><input type="checkbox" checked={topics.includes(topic)}
            disabled={review.isPending} onChange={event => setTopics(event.target.checked ? [...topics, topic] : topics.filter(item => item !== topic))} />
            {correctionLabels[topic]}</label>)}
      </fieldset>}
      <label className="admin-field">{action === 'start' ? 'Review notes (optional)' : 'Reason and instructions'}
        <textarea value={note} onChange={event => setNote(event.target.value)} required={action !== 'start'} maxLength={2000} disabled={review.isPending} />
      </label>
      {approve && <>
        <label className="admin-check"><input type="checkbox" checked={confirmed} onChange={event => setConfirmed(event.target.checked)} required />
          I reviewed the original media, specifications, variants and supply price.</label>
        <p>The public product and retail price are created separately in the catalogue.</p>
      </>}
      {review.error && <p role="alert" className="admin-error">{review.error.message}</p>}
      <div className="admin-vendor-actions">
        <button type="button" className="admin-button" onClick={close} disabled={review.isPending}>Cancel</button>
        <button type="submit" className="admin-button primary"
          disabled={review.isPending || (action !== 'start' && !note.trim()) || (approve && !confirmed) || (corrections && !topics.length)}>
          {review.isPending ? 'Saving…' : reviewActions[action]}
        </button>
      </div>
    </form>
  </VendorDialog>
}

export function ProductModeration({ product, updatedAt, status, ready }: { product: string; updatedAt: string; status: string; ready: boolean }) {
  const [action, setAction] = useState<ReviewAction | null>(null)
  const actions: ReviewAction[] = status === 'submitted' ? ['start', 'corrections', 'reject'] :
    status === 'under_review' ? ['approve', 'corrections', 'reject'] :
    status === 'approved' ? ['deactivate', 'archive'] : ['inactive', 'rejected'].includes(status) ? ['archive'] : []
  return actions.length > 0 && <section className="admin-panel admin-vendor-panel">
    <header><h2>Dataset review</h2></header>
    {status === 'under_review' && !ready && <p className="admin-notice">Approval requires at least one image and access to every linked original.</p>}
    <div className="admin-vendor-actions">{actions.map(operation => (
      <button type="button" className={`admin-button ${operation === 'approve' ? 'primary' : ''}`} key={operation}
        onClick={() => setAction(operation)} disabled={operation === 'approve' && !ready}>{reviewActions[operation]}</button>
    ))}</div>
    {action && <ProductReviewDialog product={product} updatedAt={updatedAt} action={action} close={() => setAction(null)} />}
  </section>
}

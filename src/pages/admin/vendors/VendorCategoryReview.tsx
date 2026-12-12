import type { CategoryVerification, EvidenceAction } from '../../../services/vendorAdmin'
import { vendorDate } from './format'
import { VendorEmpty, VendorStatusBadge, VendorTable } from './shared'

const documentStates = {
  missing: 'Missing',
  rejected: 'Rejected',
  expired: 'Expired',
  unverified: 'Unverified',
  expiry_required: 'Expiry date missing',
  unavailable: 'Private file unavailable',
  verified: 'Verified',
} as const

export function VendorCategoryReview({ categories, review, openDocuments }: {
  categories: CategoryVerification['categories']
  review: (action: { operation: EvidenceAction; evidence: string }) => void
  openDocuments: () => void
}) {
  if (!categories.length) return <VendorEmpty>No categories were submitted.</VendorEmpty>

  return <div className="admin-vendor-category-reviews">
    {categories.map(category => {
      const ready = category.blockers.length === 0
      const status = category.approved_at ? 'approved' : category.corrections_requested_at ? 'corrections requested' : 'pending'
      return <section className="admin-vendor-category-review" key={category.id} aria-label={category.name}>
        <div className="admin-vendor-actions"><h3>{category.name}</h3><VendorStatusBadge status={status} /></div>
        <p><strong>{ready ? 'Verification ready' : 'Verification requirements outstanding'}</strong></p>
        {category.approved_at && <p>Approved {vendorDate(category.approved_at)}</p>}
        {category.review_note && <p className="admin-vendor-breakable"><strong>Admin remarks</strong> {category.review_note}</p>}
        {category.documents.length > 0 ? <VendorTable columns={['Mandatory document', 'Uploaded file', 'Verification', 'Expires']}>
          {category.documents.map(document => <tr key={document.document_type}>
            <th scope="row">{document.document_type}{document.expiry_required && <small>Expiry date required</small>}</th>
            <td>{document.filename ?? '—'}</td>
            <td>{documentStates[document.state]}</td>
            <td>{vendorDate(document.expires_on)}</td>
          </tr>)}
        </VendorTable> : <p>This category has no additional mandatory documents.</p>}
        {category.blockers.length > 0 && <ul className="admin-vendor-requirements">
          {category.blockers.map(blocker => <li key={blocker}>{blocker}</li>)}
        </ul>}
        <div className="admin-vendor-actions">
          {category.can_review && <>
            <button type="button" className="admin-button primary" disabled={!ready}
              onClick={() => review({ operation: 'approve_category', evidence: category.id })}>Approve category</button>
            <button type="button" className="admin-button"
              onClick={() => review({ operation: 'request_category_corrections', evidence: category.id })}>Request Corrections</button>
          </>}
          {category.documents.some(document => document.document_id) &&
            <button type="button" className="admin-button" onClick={openDocuments}>Review documents</button>}
        </div>
      </section>
    })}
  </div>
}

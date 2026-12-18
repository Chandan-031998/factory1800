import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { Link, useSearchParams } from 'react-router-dom'
import { vendorQueryKey, type ReviewedDocument } from '../../../services/vendorAdmin'
import { vendorVerification } from '../../../services/vendorVerification'
import { vendorDate, vendorDocumentState, vendorFileMetadata, vendorPage } from './format'
import { DocumentDialog } from './VendorProfile'
import { VendorEmpty, VendorHeading, VendorLoading, VendorPager, VendorRefresh, VendorStatusBadge, VendorTable } from './shared'

export default function VendorDocuments() {
  const [params, setParams] = useSearchParams()
  const [preview, setPreview] = useState<ReviewedDocument | null>(null)
  const vendor = params.get('vendor')
  const page = vendorPage(params.get('page'))
  const query = useQuery({
    queryKey: [...vendorQueryKey, 'verification-documents', vendor, page],
    queryFn: () => vendorVerification.documents(vendor, page), retry: false,
  })

  return <>
    <VendorHeading title="Document Verification">
      <div className="admin-vendor-actions">
        {vendor && <Link className="admin-button" to="/admin/vendors/documents">All documents</Link>}
        <VendorRefresh refresh={() => void query.refetch()} fetching={query.isFetching} />
      </div>
    </VendorHeading>
    {query.isLoading && <VendorLoading />}
    {query.isError && <p className="admin-error" role="alert">{query.error.message}</p>}
    {query.data && <section className="admin-panel" aria-label="Vendor document results">
      {query.data.rows.length ? <VendorTable columns={['Document', 'Vendor', 'Scope', 'Validity', 'Verification', 'Replacement history', 'Actions']}>
        {query.data.rows.map(row => {
          const profile = `/admin/vendors/${row.vendor_id}?tab=documents`
          return <tr key={row.id}>
            <td className="admin-vendor-breakable">{row.filename}<div>{row.document_type}</div><div>{vendorFileMetadata(row.mime_type, row.size_bytes)}</div></td>
            <td><Link to={profile}>{row.vendor_name}</Link></td>
            <td>{row.category_request_id
              ? <Link to={`/admin/vendors/categories/${row.category_request_id}`}>{row.request_reference || 'Category request'}</Link> : 'Account'}</td>
            <td><div>Uploaded {vendorDate(row.created_at)}</div><div>Valid until {vendorDate(row.expires_on ?? null)}</div></td>
            <td><VendorStatusBadge status={vendorDocumentState(row.status, row.expires_on)} />
              {row.review_note && <div className="admin-vendor-breakable">{row.review_note}</div>}</td>
            <td>
              {row.replaces_document_id && <div><Link to={`${profile}#document-${row.replaces_document_id}`}>Previous document</Link></div>}
              {row.replaced_by && <div><Link to={`${profile}#document-${row.replaced_by}`}>Replacement document</Link></div>}
              {!row.replaces_document_id && !row.replaced_by && '—'}
            </td>
            <td><div className="admin-vendor-actions">
              {row.preview_available ? <button type="button" className="admin-button" onClick={() => setPreview(row)}>Preview or download</button>
                : <span>Private file unavailable</span>}
              <Link to={`${profile}#document-${row.id}`}>Review document</Link>
            </div></td>
          </tr>
        })}
      </VendorTable> : <VendorEmpty>No verification documents are available.</VendorEmpty>}
      <VendorPager page={page} total={query.data.count} change={value => setParams(previous => {
        const next = new URLSearchParams(previous)
        next.set('page', String(value))
        return next
      })} />
    </section>}
    {preview && <DocumentDialog document={preview} close={() => setPreview(null)} />}
  </>
}

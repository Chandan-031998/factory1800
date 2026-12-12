import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { Link } from 'react-router-dom'
import { vendorAdmin, vendorQueryKey, type EvidenceType } from '../../../services/vendorAdmin'
import { VendorEmpty, VendorHeading, VendorLoading, VendorPager, VendorRefresh, VendorStatusBadge, VendorTable } from './shared'
import { vendorDate } from './format'

export default function VendorEvidence({ type }: { type: EvidenceType }) {
  const [page,setPage] = useState(1)
  const query = useQuery({ queryKey:[...vendorQueryKey,'evidence',type,page],
    queryFn:()=>vendorAdmin.evidence(type,page), retry:false })
  const documents = type==='documents'

  return <>
    <VendorHeading title={documents?'Document Verification':'Category Requests'}>
      <VendorRefresh refresh={()=>void query.refetch()} fetching={query.isFetching} />
    </VendorHeading>
    {query.isError && <p className="admin-error" role="alert">{query.error.message}</p>}
    {query.isLoading && <VendorLoading />}
    {query.data && <>
      {query.data.rows.length ? <VendorTable columns={documents
        ? ['Vendor','Document type','Filename','Uploaded','Status','Reviewed by','Reviewed','Actions']
        : ['Vendor','Category','Status','Reviewed by','Reviewed','Actions']}>
        {query.data.rows.map(row=><tr key={`${row.vendor_id}-${row.evidence_id}`}>
          <td>{row.store_name}</td><td>{row.label}</td>
          {documents && <><td>{row.filename||'—'}</td><td>{vendorDate(row.created_at)}</td></>}
          <td><VendorStatusBadge status={row.status} /></td>
          <td>{row.reviewed_by||'—'}</td><td>{vendorDate(row.reviewed_at)}</td>
          <td><Link className="admin-button" to={`/admin/vendors/${row.vendor_id}?tab=${type}`}>Review {documents?'documents':'categories'}</Link></td>
        </tr>)}
      </VendorTable> : <VendorEmpty>{documents?'No vendor documents have been uploaded.':'No vendor category requests have been submitted.'}</VendorEmpty>}
      <VendorPager page={page} total={query.data.count} change={setPage} />
    </>}
  </>
}

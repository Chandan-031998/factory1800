import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { profileFields, vendorWorkspace, vendorWorkspaceKey, type ProfileChange } from '../../../services/vendorWorkspace'
import { vendorQueryKey } from '../../../services/vendorAdmin'
import { vendorDate } from './format'
import { VendorEmpty, VendorLoading, VendorPager, VendorStatusBadge, VendorTable } from './shared'

const uuid = /^[a-f\d]{8}-(?:[a-f\d]{4}-){3}[a-f\d]{12}$/i

export function ProfileChangeFields({change}: {change: ProfileChange}) {
  return <VendorTable columns={['Field','At submission','Proposed']}>
    {(Object.keys(profileFields) as (keyof typeof profileFields)[]).filter(field=>Object.hasOwn(change.proposed,field)).map(field=>
      <tr key={field}><th scope="row">{profileFields[field]}</th><td>{change.baseline[field] ?? '—'}</td><td>{change.proposed[field] ?? '—'}</td></tr>)}
  </VendorTable>
}

export function VendorProfileChanges({vendor, selected, showAll}: {vendor:string; selected:string|null; showAll:()=>void}) {
  const [page,setPage] = useState(1)
  const client = useQueryClient()
  const valid = !selected || uuid.test(selected)
  const query = useQuery({
    queryKey:[...vendorWorkspaceKey,'profile','admin',vendor,selected,page],
    queryFn:()=>vendorWorkspace.profile(vendor,'admin',page,selected ?? undefined),
    enabled:valid,
    retry:false,
  })
  const review = useMutation({
    mutationFn:({id,approve,note}:{id:string;approve:boolean;note:string})=>vendorWorkspace.reviewProfile(vendor,id,approve,note),
    onSuccess:async ()=>{
      await Promise.all([client.invalidateQueries({queryKey:vendorWorkspaceKey}), client.invalidateQueries({queryKey:vendorQueryKey})])
    },
  })

  if (!valid) return <p role="alert">Profile change unavailable.</p>
  if (query.isPending) return <VendorLoading/>
  if (query.isError) return <p role="alert" className="admin-error">Profile changes are unavailable.</p>
  return <>
    {selected && <button className="admin-button" onClick={()=>{setPage(1);showAll()}}>Show all change requests</button>}
    {query.data.rows.length === 0 && <VendorEmpty>{selected ? 'Profile change unavailable.' : 'No profile change requests.'}</VendorEmpty>}
    {query.data.rows.map(change=><section className="admin-panel admin-vendor-panel" key={change.id}>
      <header><h3>{vendorDate(change.created_at)}</h3><VendorStatusBadge status={change.state}/></header>
      <ProfileChangeFields change={change}/>
      {change.review_note && <p>{change.review_note}</p>}
      {change.state === 'pending' && <form onSubmit={event=>{
        event.preventDefault()
        const submitter = (event.nativeEvent as SubmitEvent).submitter
        const note = String(new FormData(event.currentTarget).get('note') ?? '').trim()
        if (note.length >= 3) review.mutate({id:change.id,approve:submitter?.getAttribute('value')==='approve',note})
      }}>
        <label className="admin-field">Review reason<textarea name="note" required minLength={3} maxLength={1000}/></label>
        <div className="admin-vendor-actions">
          <button value="approve" className="admin-button primary" disabled={review.isPending}>Approve changes</button>
          <button value="reject" className="admin-button" disabled={review.isPending}>Reject changes</button>
        </div>
      </form>}
    </section>)}
    {review.error && <p className="admin-error" role="alert">{review.error.message}</p>}
    {!selected && <VendorPager page={page} total={query.data.count} change={setPage}/>}
  </>
}

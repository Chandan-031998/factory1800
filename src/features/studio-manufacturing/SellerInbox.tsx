import { useState } from 'react'
import { Link } from 'react-router-dom'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useAuth } from '../../context/AuthContext'
import { isStudioId } from '../custom-studio/draft'
import { vendorWorkspace, vendorWorkspaceKey, type InboxRow } from '../../services/vendorWorkspace'
import { VendorPager } from '../../pages/admin/vendors/shared'
import { AdminSection, ErrorText } from '../studio-management/shared'

function destination(item: InboxRow, vendor: string, studio: boolean) {
  if (studio && isStudioId(item.request_id ?? null)) return `/custom-requests?request=${item.request_id}&vendor=${vendor}`
  const change = item.destination?.match(/^\/settings\?section=profile&change=([a-f\d-]+)$/i)?.[1]
  if (isStudioId(change ?? null)) return `/seller/account?tab=profile&vendor=${vendor}&change=${change}`
}

export function SellerInbox({vendor,studio = false}: {vendor:string;studio?:boolean}) {
  const {user} = useAuth()
  const [page,setPage] = useState(1)
  const client = useQueryClient()
  const prefix = [...vendorWorkspaceKey,'inbox',user?.id,vendor,studio]
  const inbox = useQuery({
    queryKey:[...prefix,page],queryFn:()=>vendorWorkspace.inbox(vendor,page,studio),retry:false,refetchInterval:60_000,
  })
  const read = useMutation({
    mutationFn:(id?:string)=>vendorWorkspace.read(vendor,studio,id),
    onSuccess:()=>client.invalidateQueries({queryKey:prefix}),
  })
  return <AdminSection title={studio?'Studio inbox':'Vendor inbox'} actions={<div className="admin-vendor-actions">
    <button type="button" className="admin-button" onClick={()=>void inbox.refetch()} disabled={inbox.isFetching}>Refresh</button>
    {Boolean(inbox.data?.unread)&&<button type="button" className="admin-button" disabled={read.isPending}
      onClick={()=>read.mutate(undefined)}>Mark all as read</button>}
  </div>}>
    <ErrorText error={inbox.error??read.error}/>
    {inbox.isPending && <p role="status">Loading notifications…</p>}
    {inbox.data && <>
      <p role="status">{inbox.data.unread} unread</p>
      {!inbox.data.count && <p>No notifications yet.</p>}
      <div className="account-list">{inbox.data.rows.map(item=>{
        const link = destination(item,vendor,studio)
        return <article key={item.id}>
          <strong>{item.title}</strong><span>{item.body}</span>
          <small>{new Date(item.created_at).toLocaleString('en-IN')}</small>
          <div className="admin-vendor-actions">
            {link && <Link to={link} onClick={()=>{if (!item.read_at) read.mutate(item.id)}}>Open record</Link>}
            {!link && item.destination && <span>Open this record in the Windows Vendor portal.</span>}
            {!item.read_at && <button type="button" className="admin-button" disabled={read.isPending} onClick={()=>read.mutate(item.id)}>Mark as read</button>}
          </div>
        </article>
      })}</div>
      <VendorPager page={page} total={inbox.data.count} change={setPage}/>
    </>}
  </AdminSection>
}

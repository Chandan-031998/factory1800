import {useState} from 'react'
import {useMutation,useQuery,useQueryClient} from '@tanstack/react-query'
import {AdminPagination} from '../../components/admin/AdminPagination'
import {requireSupabase} from '../../lib/supabase'
import {storageService} from '../../services/storage'
import type {Json} from '../../types/database.types'

type Application={user_id:string;name:string|null;email:string;status:string;updated_at:string}
type RecordDetail=Application&{profile:Record<string,string|string[]>;documents:{id:string;kind:string;object_path:string}[]}
const stages:Record<string,string[]>={
  pending_verification:['under_review','rejected'],
  under_review:['approved','rejected'],
  rejected:['under_review'],
  approved:['suspended'],
  suspended:['approved'],
}
const title=(value:string)=>value.replaceAll('_',' ')

async function review<T>(action:string,target?:string,details?:Json) {
  const result=await requireSupabase().rpc('core_logistics_portal_review',{action,target,details})
  if(result.error)throw new Error(result.error.message)
  return result.data as T
}

export function LogisticsPortalReview({ ridersOnly = false }: { ridersOnly?: boolean }) {
  const [open,setOpen]=useState(false)
  const [page,setPage]=useState(1)
  const [selected,setSelected]=useState('')
  const client=useQueryClient()
  const key=['admin','logistics-portal-review']
  const list=useQuery({queryKey:[...key,'list',ridersOnly,page],queryFn:async()=>{
    if(!ridersOnly)return review<{count:number;rows:Application[]}>('list',undefined,{page})
    const {data,error}=await requireSupabase().rpc('core_hd1_admin',{action:'applications',details:{page}})
    if(error)throw new Error(error.message)
    return data as {count:number;rows:Application[]}
  },enabled:open})
  const detail=useQuery({queryKey:[...key,'detail',selected],queryFn:()=>review<RecordDetail>('detail',selected),enabled:open&&!!selected})
  const save=useMutation({mutationFn:(status:string)=>review('status',selected,{status,version:detail.data?.updated_at??null}),
    onSuccess:async()=>{
      await Promise.all([client.invalidateQueries({queryKey:key}),client.invalidateQueries({queryKey:['admin','delivery-partners']}),
        client.invalidateQueries({queryKey:['admin','logistics-portal-rollout']}),
        client.invalidateQueries({queryKey:['admin','managed-riders']})])
    }})
  const sign=useMutation({mutationFn:(path:string)=>storageService.signedUrl('logistics-applications',path)})
  const error=list.error??detail.error??save.error??sign.error
  const row=detail.data
  return <details className="admin-assignment-card" onToggle={event=>setOpen(event.currentTarget.open)}>
    <summary>{ridersOnly?'Rider applications and verification':'Logistics Portal applications'}</summary>
    {open&&<>
      {error&&<p role="alert" className="admin-error">{error.message}</p>}
      {list.isPending&&<p role="status">Loading partner applications…</p>}
      {list.data?.count===0&&<p>No portal applications.</p>}
      {list.data?.rows.map(item=><p key={item.user_id}>
        <button type="button" className="admin-button" onClick={()=>{sign.reset();save.reset();setSelected(item.user_id)}}>
          {item.name??item.email}
        </button> · {title(item.status)}
      </p>)}
      {list.data&&<AdminPagination page={page} count={list.data.count} change={setPage}/>}
      {selected&&detail.isPending&&<p role="status">Loading application details…</p>}
      {row&&<section className="admin-panel">
        <h3>{row.email}</h3>
        <dl className="admin-kv">{Object.entries(row.profile).flatMap(([field,value])=>[
          <dt key={field+'name'}>{title(field)}</dt>,<dd key={field}>{Array.isArray(value)?value.join(', '):value}</dd>,
        ])}</dl>
        {row.documents.map(doc=><button key={doc.id} className="admin-button" type="button"
          disabled={sign.isPending} onClick={()=>sign.mutate(doc.object_path)}>Prepare {title(doc.kind)} document</button>)}
        {sign.data&&<p><a href={sign.data} target="_blank" rel="noreferrer">Open private application document</a></p>}
        <div className="admin-actions">{stages[row.status]?.map(status=><button className="admin-button" type="button"
          key={status} disabled={save.isPending} onClick={()=>{if(window.confirm(`Change this application to ${title(status)}?`))save.mutate(status)}}>
          {title(status)}
        </button>)}</div>
        {save.isSuccess&&<p role="status">Application status updated.</p>}
      </section>}
    </>}
  </details>
}

export function LogisticsPortalInvite({partner,email}:{partner:string;email:string|null}) {
  const invite=useMutation({mutationFn:(address:string)=>review<{id:string;expires_at:string}>('invite',partner,{email:address})})
  const origin=import.meta.env.VITE_LOGISTICS_PORTAL_URL?.trim()||'https://logistics.shopfactory1800.com'
  const link=invite.data?`${origin.replace(/\/$/,'')}/register?invite=${encodeURIComponent(invite.data.id)}`:''
  return <details className="admin-assignment-card">
    <summary>Invite an existing partner to the Logistics Portal</summary>
    <form className="admin-form" onSubmit={event=>{
      event.preventDefault()
      const form=new FormData(event.currentTarget)
      invite.mutate(String(form.get('email')).trim())
    }}>
      <label className="admin-field">Invitation email<input type="email" name="email" required defaultValue={email??''}/></label>
      <button className="admin-button" disabled={invite.isPending}>Create invitation link</button>
    </form>
    {invite.error&&<p role="alert" className="admin-error">{invite.error.message}</p>}
    {link&&<label className="admin-field">Invitation link for the verified email<input value={link} readOnly onFocus={event=>event.target.select()}/></label>}
  </details>
}

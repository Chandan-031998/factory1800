import {useMutation,useQuery,useQueryClient} from '@tanstack/react-query'
import {useAuth} from '../../context/AuthContext'
import {requireSupabase} from '../../lib/supabase'
import {logistics} from '../../services/logistics'
import {storageService} from '../../services/storage'

const bucket='logistics-partner-documents'
export function LogisticsPartnerDocuments({partner}:{partner:string}) {
  const {user}=useAuth()
  const key=['admin','logistics-config','documents',partner]
  const client=useQueryClient()
  const docs=useQuery({queryKey:key,queryFn:()=>logistics.partnerDocuments(partner),retry:false})
  const upload=useMutation({mutationFn:async(form:FormData)=>{
    const file=form.get('file')
    if(!user||!(file instanceof File)||!file.size)throw new Error('Select a partner document.')
    const path=`${user.id}/${partner}/${crypto.randomUUID()}`
    const {error}=await requireSupabase().storage.from(bucket).upload(path,file)
    if(error)throw new Error(error.message)
    return logistics.partnerDocuments(partner,{kind:String(form.get('kind')),object_path:path})
  },onSuccess:result=>client.setQueryData(key,result)})
  const open=useMutation({mutationFn:(path:string)=>storageService.signedUrl(bucket,path)})
  const error=docs.error??upload.error??open.error
  return <details className="admin-assignment-card">
    <summary>Private partner documents</summary>
    {error&&<p role="alert" className="admin-error">{error.message}</p>}
    {docs.isPending&&<p role="status">Loading documents…</p>}
    {upload.isSuccess&&<p role="status">Partner document saved.</p>}
    {docs.data?.length===0&&<p>No documents uploaded.</p>}
    {docs.data?.map(doc=><button type="button" className="admin-button" key={doc.id}
      onClick={()=>open.mutate(doc.object_path)}>{doc.kind} · {new Date(doc.created_at).toLocaleDateString('en-IN')}</button>)}
    {open.data&&<a href={open.data} target="_blank" rel="noreferrer">Open private document</a>}
    <form className="admin-form" onSubmit={event=>{event.preventDefault();upload.mutate(new FormData(event.currentTarget))}}>
      <label className="admin-field">Document type<select name="kind"><option value="registration">Business registration</option>
        <option value="gst">GST documentation</option><option value="agreement">Partner agreement</option><option value="bank">Bank evidence</option>
      </select></label>
      <label className="admin-field">Partner document<input type="file" required name="file" accept="application/pdf,image/jpeg,image/png,image/webp"/></label>
      <button className="admin-button" disabled={upload.isPending}>Upload private document</button>
    </form>
  </details>
}

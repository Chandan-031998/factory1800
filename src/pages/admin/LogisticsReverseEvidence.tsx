import {useMutation,useQuery,useQueryClient} from '@tanstack/react-query'
import {useAuth} from '../../context/AuthContext'
import {requireSupabase} from '../../lib/supabase'
import {storageService} from '../../services/storage'
import {logistics,rupeesToPaise} from '../../services/logistics'

export function LogisticsReverseEvidence({id}:{id:string}) {
  const {user}=useAuth()
  const client=useQueryClient()
  const key=['admin','logistics-reverse',id]
  const record=useQuery({queryKey:key,queryFn:()=>logistics.reverse(id),retry:false})
  const open=useMutation({mutationFn:(path:string)=>storageService.signedUrl('logistics-evidence',path)})
  const save=useMutation({mutationFn:async(form:FormData)=>{
    if(!user)throw new Error('Sign in to update reverse pickup evidence.')
    const fields=Object.fromEntries(form.entries())
    for(const name of ['receipt_path','collection_path']){
      const file=fields[name]
      if(file instanceof File&&file.size){
        const path=`${user.id}/returns/${id}/${crypto.randomUUID()}`
        const {error}=await requireSupabase().storage.from('logistics-evidence').upload(path,file)
        if(error)throw new Error(error.message)
        fields[name]=path
      }else fields[name]=''
    }
    return logistics.reverse(id,{
      courier:String(fields.courier),tracking_url:String(fields.tracking_url),note:String(fields.note),
      charge_paise:String(fields.charge).trim()?rupeesToPaise(fields.charge):null,
      receipt_path:String(fields.receipt_path),collection_path:String(fields.collection_path),
    })
  },onSuccess:data=>client.setQueryData(key,data)})
  const data=record.data
  const error=record.error??save.error??open.error
  return <details className="admin-assignment-card">
    <summary>Reverse courier booking and evidence</summary>
    {record.isPending&&<p role="status">Loading return booking…</p>}
    {error&&<p role="alert" className="admin-error">{error.message}</p>}
    {save.isSuccess&&<p role="status">Reverse pickup details saved.</p>}
    {open.data&&<a href={open.data} target="_blank" rel="noreferrer">Download private evidence</a>}
    {data&&<form className="admin-form" key={JSON.stringify(data)} onSubmit={event=>{event.preventDefault();save.mutate(new FormData(event.currentTarget))}}>
      <label className="admin-field">External courier<input name="courier" maxLength={120} defaultValue={data.courier??''}/></label>
      <label className="admin-field">Reverse courier tracking URL<input name="tracking_url" type="url" maxLength={500} defaultValue={data.tracking_url??''}/></label>
      <label className="admin-field">Return shipping charge (₹)<input name="charge" type="number" min="0" max="21474836.47" step=".01"
        defaultValue={data.charge_paise!=null?data.charge_paise/100:''}/></label>
      <label className="admin-field">Private receipt<input name="receipt_path" type="file" accept="application/pdf,image/jpeg,image/png,image/webp"/></label>
      <label className="admin-field">Proof of collection<input name="collection_path" type="file" accept="application/pdf,image/jpeg,image/png,image/webp"/></label>
      <label className="admin-field full">Internal return logistics note<textarea name="note" maxLength={2000} defaultValue={data.note??''}/></label>
      {data.receipt_path&&<button className="admin-button" type="button" onClick={()=>open.mutate(data.receipt_path!)}>Open saved receipt</button>}
      {data.collection_path&&<button className="admin-button" type="button" onClick={()=>open.mutate(data.collection_path!)}>Open collection evidence</button>}
      <button className="admin-button" disabled={save.isPending}>Save reverse courier details</button>
    </form>}
  </details>
}

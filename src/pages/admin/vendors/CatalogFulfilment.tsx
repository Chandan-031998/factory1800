import { newRequestId } from '../../../lib/requestId'
import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Link } from 'react-router-dom'
import { requireSupabase } from '../../../lib/supabase'
import { catalogVendors } from '../../../services/catalogVendors'
import type { Json } from '../../../types/database.types'
import { VendorLoading } from './shared'
import { fulfilmentLabels } from './format'

const checks = [
  ['product_verified','Product verified'],
  ['quantity_verified','Quantity verified'],
  ['variant_verified','Variant verified'],
  ['customization_verified','Customization verified or does not apply'],
  ['packaging_verified','Packaging verified'],
] as const

export function CatalogFulfilment({ id, status, refresh }: {id:string;status:string;refresh:()=>Promise<unknown>}) {
  const client = useQueryClient()
  const detail = useQuery({queryKey:['admin','catalog-fulfilment',id],queryFn:()=>catalogVendors.pickup(id),retry:false})
  const [photoUrl,setPhotoUrl]=useState('')
  const [photoPaths,setPhotoPaths]=useState<string[]>([])
  const upload=useMutation({
    mutationFn:async(files:File[])=>{
      if(files.length>5||files.some(file=>!['image/jpeg','image/png','image/webp'].includes(file.type)||file.size>15*1024*1024)) {
        throw new Error('Choose up to five JPEG, PNG, or WebP photos under 15 MB each.')
      }
      const supabase=requireSupabase()
      const {data:{user}}=await supabase.auth.getUser()
      if(!user)throw new Error('Sign in to attach inspection photos.')
      const bucket=supabase.storage.from('return-attachments')
      const paths:string[]=[]
      try {
        for(const file of files){
          const extension=file.type==='image/jpeg'?'jpg':file.type.slice(6)
          const path=`${user.id}/catalog-inspection-${newRequestId()}.${extension}`
          const {error}=await bucket.upload(path,file)
          if(error)throw new Error(error.message)
          paths.push(path)
        }
      } catch(error) {
        if(paths.length)await bucket.remove(paths)
        throw error
      }
      return paths
    },
    onSuccess:setPhotoPaths,
  })
  const sign=useMutation({
    mutationFn:async(path:string)=>{
      const {data,error}=await requireSupabase().storage.from('return-attachments').createSignedUrl(path,300)
      if(error)throw new Error(error.message)
      return data.signedUrl
    },
    onSuccess:setPhotoUrl,
  })
  const update = useMutation({
    mutationFn:({operation,payload}:{operation:string;payload:Record<string,Json>})=> operation==='transition'
      ? catalogVendors.transition(id,String(payload.status)) : operation==='reminder' ? catalogVendors.remind(id) : catalogVendors.logistics(id,operation,payload),
    onSuccess:async ()=>{
      await Promise.all([detail.refetch(),refresh(),client.invalidateQueries({queryKey:['admin','orders']}),
        client.invalidateQueries({queryKey:['admin','catalog-order-allocations']})])
    },
  })
  if (detail.isPending) return <VendorLoading/>
  if (detail.error) return <p role="alert" className="admin-error">{detail.error.message}</p>
  if (!detail.data) return null
  const {parent_id,pickup_address,shipment} = detail.data
  return <section className="admin-panel admin-vendor-panel">
    <header><h2>Factory1800 fulfilment</h2><Link to={`/admin/orders/${parent_id}`}>Customer order</Link></header>
    <p>{fulfilmentLabels[status]??status}</p>
    {pickup_address && <p>Pickup address · {pickup_address}</p>}
    {shipment?.pickup_scheduled_at && <p>Pickup scheduled · {new Date(shipment.pickup_scheduled_at).toLocaleString('en-IN')}</p>}
    {shipment?.package_details && <p>Package · {shipment.package_details}</p>}
    {shipment?.picked_up_at && <p>Handover recorded · {new Date(shipment.picked_up_at).toLocaleString('en-IN')}</p>}
    {shipment?.inspection_result && <p>Quality inspection · {shipment.inspection_result}</p>}
    {(update.error||upload.error||sign.error) && <p role="alert" className="admin-error">{(update.error??upload.error??sign.error)?.message}</p>}
    {shipment?.inspection_photos?.map((path,index)=><button key={path} className="admin-button" onClick={()=>sign.mutate(path)} disabled={sign.isPending}>Prepare inspection photo {index+1}</button>)}
    {photoUrl&&<p><a href={photoUrl} target="_blank" rel="noreferrer">Open inspection photo</a></p>}
    {update.isSuccess && <p role="status">Fulfilment updated.</p>}
    {['new','accepted','processing'].includes(status)&&<button className="admin-button" disabled={update.isPending}
      onClick={()=>update.mutate({operation:'reminder',payload:{}})}>Send vendor reminder</button>}
    {status==='ready_to_ship' && shipment && <>
      {!shipment.picked_up_at && <>
        <form className="admin-form" onSubmit={event=>{
          event.preventDefault()
          const form=new FormData(event.currentTarget)
          const scheduled=new Date(String(form.get('scheduled')))
          update.mutate({operation:'schedule',payload:{scheduled_at:scheduled.toISOString(),package_details:String(form.get('package'))}})
        }}>
          <label className="admin-field">Pickup time<input type="datetime-local" name="scheduled" required/></label>
          <label className="admin-field">Package details<input name="package" defaultValue={shipment.package_details??''} maxLength={1000} required/></label>
          <div className="admin-actions full"><button className="admin-button primary" disabled={update.isPending}>Schedule pickup</button>
            {shipment.pickup_scheduled_at&&<button type="button" className="admin-button" disabled={update.isPending}
              onClick={()=>update.mutate({operation:'handover',payload:{}})}>Record handover</button>}</div>
        </form>
      </>}
      {shipment.picked_up_at && <form className="admin-form" onSubmit={event=>{
        event.preventDefault()
        const form=new FormData(event.currentTarget)
        const verified=Object.fromEntries(checks.map(([key])=>[key,form.has(key)]))
        update.mutate({operation:'inspection',payload:{...verified,result:String(form.get('result')),condition:String(form.get('condition')),
          rejection_reason:String(form.get('reason')),replacement_instructions:String(form.get('replacement')),...(photoPaths.length?{photos:photoPaths}:{})}})
      }}>
        <h3 className="full">Quality inspection</h3>
        <label className="admin-field full">Product and packaging condition<textarea name="condition" maxLength={1000} required/></label>
        {checks.map(([key,label])=><label key={key} className="admin-check"><input type="checkbox" name={key}/>{label}</label>)}
        <label className="admin-field full">Result<select name="result"><option value="passed">Passed</option><option value="failed">Failed</option></select></label>
        <label className="admin-field">Rejection reason<input name="reason" maxLength={1000}/></label>
        <label className="admin-field">Correction or replacement instructions<input name="replacement" maxLength={1000}/></label>
        <label className="admin-field full">Inspection photos<input type="file" accept="image/jpeg,image/png,image/webp" multiple
          disabled={upload.isPending||update.isPending} onChange={event=>{setPhotoPaths([]);upload.mutate(Array.from(event.target.files??[]))}}/>
          {upload.isPending?'Uploading…':photoPaths.length?`${photoPaths.length} photo(s) ready`:null}</label>
        <button className="admin-button primary" disabled={update.isPending||upload.isPending}>Save inspection</button>
      </form>}
      {shipment.inspection_result==='passed' && <form className="admin-form" onSubmit={event=>{
        event.preventDefault()
        const form=new FormData(event.currentTarget)
        update.mutate({operation:'dispatch',payload:{courier:String(form.get('courier')),tracking_number:String(form.get('awb')),
          tracking_url:String(form.get('tracking_url')),expected_delivery_at:String(form.get('expected')??'')||null}})
      }}>
        <h3 className="full">Dispatch shipment</h3>
        <label className="admin-field">Courier<input name="courier" maxLength={120} required/></label>
        <label className="admin-field">Tracking number<input name="awb" maxLength={120} required/></label>
        <label className="admin-field">Tracking URL<input name="tracking_url" type="url" maxLength={500}/></label>
        <label className="admin-field">Estimated delivery<input name="expected" type="date"/></label>
        <button className="admin-button primary" disabled={update.isPending}>Record dispatch</button>
      </form>}
    </>}
    <SupplyInvoice id={id} number={detail.data.invoice_number} path={detail.data.invoice_path} refresh={detail.refetch}/>
    {status==='shipped' && <button className="admin-button primary" disabled={update.isPending}
      onClick={()=>update.mutate({operation:'transition',payload:{status:'delivered'}})}>Confirm delivery</button>}
  </section>
}

function SupplyInvoice({id,number,path,refresh}:{id:string;number:string|null;path:string|null;refresh:()=>Promise<unknown>}) {
  const upload=useMutation({
    mutationFn:async (form:FormData)=>{
      const file=form.get('pdf')
      if(!(file instanceof File)||file.type!=='application/pdf'||file.size===0||file.size>15*1024*1024) {
        throw new Error('Choose a PDF invoice under 15 MB.')
      }
      const supabase=requireSupabase()
      const {data:{user}}=await supabase.auth.getUser()
      if(!user) throw new Error('Sign in to record supplier invoices.')
      const attachment=`${user.id}/vendor-invoice-${newRequestId()}.pdf`
      const saved=await supabase.storage.from('return-attachments').upload(attachment,file)
      if(saved.error) throw new Error(saved.error.message)
      await catalogVendors.recordVendorInvoice(id,String(form.get('number')),attachment,String(form.get('reason')??''))
    },
    onSuccess:refresh,
  })
  const open=useMutation({mutationFn:async (document:string)=>{
    const {data,error}=await requireSupabase().storage.from('return-attachments').createSignedUrl(document,300)
    if(error) throw new Error(error.message)
    return data.signedUrl
  }})
  return <details className="admin-assignment-card">
    <summary>Vendor supply invoice</summary>
    {number&&<p>Recorded invoice · {number}</p>}
    {path&&<button className="admin-button" disabled={open.isPending} onClick={()=>open.mutate(path)}>Prepare private invoice</button>}
    {open.data&&<p><a href={open.data} target="_blank" rel="noreferrer">Open invoice PDF</a></p>}
    {(upload.error||open.error)&&<p className="admin-error" role="alert">{(upload.error??open.error)?.message}</p>}
    {upload.isSuccess&&<p role="status">Supplier invoice recorded.</p>}
    <form className="admin-form" onSubmit={event=>{event.preventDefault();upload.mutate(new FormData(event.currentTarget))}}>
      <label className="admin-field">Invoice number<input name="number" required defaultValue={number??''} maxLength={100}/></label>
      <label className="admin-field">Invoice PDF<input name="pdf" type="file" accept="application/pdf" required/></label>
      {path&&<label className="admin-field full">Correction reason<textarea name="reason" required minLength={3} maxLength={2000}/></label>}
      <button className="admin-button" disabled={upload.isPending}>Save supplier invoice</button>
    </form>
  </details>
}

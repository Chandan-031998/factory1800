import { useMutation, useQuery } from '@tanstack/react-query'
import { requireSupabase } from '../../lib/supabase'
import type { Json } from '../../types/database.types'

export function CatalogueGroupItems({kind,id,close}:{kind:'collection'|'bundle';id:string;close:()=>void}) {
  const query=useQuery({
    queryKey:['admin','group-items',kind,id],
    queryFn:async()=>{
      const client=requireSupabase()
      if(kind==='collection'){
        const {data,error}=await client.from('collection_products').select('product_id').eq('collection_id',id).order('sort_order').order('product_id')
        if(error)throw new Error(error.message)
        return (data??[]).map(item=>item.product_id).join('\n')
      }
      const {data,error}=await client.from('bundle_items').select('product_id,quantity,variant_id,is_required').eq('bundle_id',id).order('sort_order').order('product_id')
      if(error)throw new Error(error.message)
      return (data??[]).map(item=>[item.product_id,item.quantity,item.variant_id??'',item.is_required?'required':'optional'].join(', ')).join('\n')
    },
  })
  const save=useMutation({
    mutationFn:async(text:string)=>{
      const entries=text.split(/\r?\n/).map(row=>row.trim()).filter(Boolean)
      const items:Json=kind==='collection'?entries:entries.map(row=>{
        const [product_id,count,variant,requirement]=row.split(',').map(field=>field.trim())
        const quantity=Number(count)
        if(!product_id||!Number.isInteger(quantity)||quantity<1||quantity>99||
          (requirement&&requirement!=='required'&&requirement!=='optional')) throw new Error('Enter an ID and quantity (1–99) for each bundle component.')
        return {product_id,quantity,variant_id:variant||null,is_required:requirement!=='optional'}
      })
      const {error}=await requireSupabase().rpc('save_catalogue_group_items',{kind,target:id,items})
      if(error)throw new Error(error.message)
    },
    onSuccess:async()=>{await query.refetch();close()},
  })
  return <section className="admin-panel">
    <h2>{kind==='collection'?'Collection products':'Draft bundle components'}</h2>
    {query.isPending&&<p role="status">Loading items…</p>}
    {(query.error??save.error)&&<p className="admin-error" role="alert">{(query.error??save.error)?.message}</p>}
    {query.isSuccess&&<form className="admin-form" onSubmit={event=>{
      event.preventDefault()
      save.mutate(String(new FormData(event.currentTarget).get('items')??''))
    }}>
      <label className="admin-field full">{kind==='collection'?'Product IDs, one per line in display order':
        'One per line in display order. Product ID, quantity, optional variant ID, required or optional'}
        <textarea name="items" rows={8} defaultValue={query.data}/>
      </label>
      <button className="admin-button primary" disabled={save.isPending}>Save items</button>
      <button className="admin-button" type="button" onClick={close}>Close</button>
    </form>}
  </section>
}

import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { requireSupabase } from '../../../lib/supabase'
import { adminDataService } from '../../../services/adminData'
import { catalogVendors, type CatalogAssignment } from '../../../services/catalogVendors'
import { catalogueSources } from '../../../services/catalogueSources'
import { productService } from '../../../services/product'
import { formatPrice } from '../../../lib/format'
import { VendorDialog, VendorLoading } from './shared'

export function CatalogAssignmentDialog({ ids, close, saved }: { ids:string[]; close:()=>void; saved:(message:string)=>void }) {
  const client = useQueryClient()
  const [search,setSearch] = useState('')
  const [supplier,setSupplier] = useState('')
  const state = useQuery({queryKey:['admin','catalog-assignment-detail',ids],queryFn:()=>catalogVendors.state(ids),retry:false})
  const products = useQuery({queryKey:['admin','catalog-assignment-products',ids],queryFn:()=>Promise.all(ids.map(id=>adminDataService.product(id)))})
  const vendors = useQuery({queryKey:['admin','catalog-assignment-choices',ids,search],queryFn:()=>catalogVendors.choices(ids,search),retry:false})
  const categories = useQuery({queryKey:['admin','categories'],queryFn:adminDataService.categories})
  const variantIds=products.data?.flatMap(product=>product.variants.filter(variant=>variant.is_active).map(variant=>variant.id))??[]
  const stock=useQuery({queryKey:['admin','catalog-assignment-stock',variantIds],enabled:variantIds.length>0,queryFn:async()=>{
    const {data,error}=await requireSupabase().from('inventory').select('variant_id,quantity_on_hand,quantity_reserved').in('variant_id',variantIds)
    if(error) throw new Error(error.message)
    return data??[]
  }})
  const [removal,setRemoval] = useState<CatalogAssignment>()
  const changes = useMutation({
    mutationFn:async (form:FormData) => {
      if (removal) return catalogVendors.remove(removal.id,String(form.get('reason')))
      if (!supplier) throw new Error('Choose an eligible vendor.')
      const assignments=ids.map(id=>{
        const active=state.data?.find(item=>item.product_id===id&&!item.ended_at)
        const price=Math.round(Number(form.get(`price-${id}`))*100)
        const days=Number(form.get(`days-${id}`))
        const customization=form.has(`custom-${id}`)
        const vendorNotes=String(form.get(`vendor-notes-${id}`)??'').trim()
        const reason=String(form.get(`replace-${id}`)??'').trim()
        const replacing=active&&(active.vendor_id!==supplier||active.supply_price_paise!==price||
          active.preparation_days!==days||active.customization_available!==customization)
        if(replacing&&reason.length<3)throw new Error('Enter a reason for each assignment whose supplier or confirmed terms will change.')
        return {
          product_id:id,
          expected_assignment_id:active?.id??null,
          supply_price_paise:price,
          preparation_days:days,
          customization_available:customization,
          notes:String(form.get(`notes-${id}`)??''),
          ...(vendorNotes||(active?.vendor_id===supplier&&active.vendor_notes)?{vendor_notes:vendorNotes}:{}),
          ...(reason?{replacement_reason:reason}:{}),
        }
      })
      if(assignments.some(item=>item.vendor_notes!==undefined||item.replacement_reason!==undefined)) {
        await catalogueSources.history({product:ids[0]})
      }
      return catalogVendors.save(supplier,assignments)
    },
    onSuccess:async () => {
      for (const key of ['catalog-assignment-detail','catalog-assignments','catalog-assignment-stock','catalog-assignment-vendors','products','inventory','catalogue-sources']) {
        await client.invalidateQueries({queryKey:['admin',key]})
      }
      await client.invalidateQueries({queryKey:['products']})
      saved(removal?'Vendor assignment removed.':'Vendor assignment saved.')
    },
  })
  const proposal=useMutation({
    mutationFn:({assignment,approved}:{assignment:CatalogAssignment;approved:boolean})=>
      catalogVendors.reviewPrice(assignment.id,assignment.proposed_price_paise!,approved),
    onSuccess:async ()=>{
      await client.invalidateQueries({queryKey:['admin','catalog-assignments']})
      await client.invalidateQueries({queryKey:['admin','products']})
      saved('Vendor price proposal reviewed.')
    },
  })
  const error = proposal.error ?? changes.error ?? state.error ?? products.error ?? categories.error ?? vendors.error
  return <VendorDialog title={removal?'Remove vendor assignment':'Vendor product assignment'} close={close} busy={changes.isPending||proposal.isPending} wide>
    <form className="admin-form" onSubmit={event=>{event.preventDefault();changes.mutate(new FormData(event.currentTarget))}}>
      {error && <p className="admin-error full" role="alert">{error.message}</p>}
      {removal ? <>
        <p className="full">Remove {removal.vendor_name} from future fulfilment for this product? Confirmed orders keep their supplier.</p>
        <label className="admin-field full">Reason<textarea name="reason" required minLength={3} maxLength={2000}/></label>
      </> : <>
        <label className="admin-field">Search eligible vendors<input value={search} maxLength={120} onChange={event=>{setSearch(event.target.value);setSupplier('')}} /></label>
        <label className="admin-field">Vendor<select value={supplier} onChange={event=>setSupplier(event.target.value)} required disabled={vendors.isPending}>
          <option value="">{vendors.isPending?'Checking category permissions…':'Choose a vendor'}</option>
          {vendors.data?.map(vendor=><option key={vendor.id} value={vendor.id}>{vendor.store_name}</option>)}
        </select></label>
        {vendors.data?.length===0 && <p className="full">No matching vendor is approved for every selected product’s category.</p>}
        {(products.isPending || state.isPending) && <div className="full"><VendorLoading/></div>}
        {state.data && products.data?.map(({product,variants,images})=>{
          const active = state.data.find(item=>item.product_id===product.id&&!item.ended_at)
          const image = images.find(item=>item.is_primary) ?? images[0]
          return <fieldset key={product.id} className="full admin-panel admin-assignment-card">
            <legend>{product.name}</legend>
            <div className="admin-product-cell">
              {image && <img src={productService.publicImageUrl(image.storage_path)} alt="" />}
              <div><p>{categories.data?.find(category=>category.id===product.category_id)?.name}</p>
                {active && <p>{active.vendor_name} · {active.confirmed_at?'Availability confirmed':'Awaiting availability'}</p>}
                {active?.proposed_price_paise && <div><p>Vendor price proposal {formatPrice(active.proposed_price_paise/100)}</p>
                  {ids.length===1&&<div className="admin-actions">
                    <button type="button" className="admin-button" disabled={proposal.isPending||changes.isPending}
                      onClick={()=>{if(window.confirm('Approve the proposed supply price for future orders?'))proposal.mutate({assignment:active,approved:true})}}>Approve price</button>
                    <button type="button" className="admin-button" disabled={proposal.isPending||changes.isPending}
                      onClick={()=>proposal.mutate({assignment:active,approved:false})}>Decline price</button>
                  </div>}
                </div>}
              </div>
            </div>
            <div className="admin-table-wrap"><table className="admin-table">
              <thead><tr><th>Variant</th><th>SKU</th><th>Retail price</th><th>Available</th><th>Reserved</th></tr></thead>
              <tbody>{variants.filter(variant=>variant.is_active).map(variant=>{const quantity=stock.data?.find(item=>item.variant_id===variant.id);return <tr key={variant.id}>
                <td>{variant.title??'Default'}</td><td>{variant.sku}</td><td>{formatPrice(variant.selling_price_paise/100)}</td>
                <td>{quantity?quantity.quantity_on_hand-quantity.quantity_reserved:'—'}</td><td>{quantity?.quantity_reserved??'—'}</td>
              </tr>})}</tbody>
            </table></div>
            <div className="admin-form">
              <label className="admin-field">Agreed vendor unit price (₹)<input name={`price-${product.id}`} type="number" min=".01" max="21474836.47" step=".01"
                defaultValue={active?active.supply_price_paise/100:undefined} required /></label>
              <label className="admin-field">Preparation days<input name={`days-${product.id}`} type="number" min="0" max="365" step="1"
                defaultValue={active?.preparation_days} required /></label>
              <label className="admin-check full"><input name={`custom-${product.id}`} type="checkbox" defaultChecked={active?.customization_available}/>Customization available</label>
              <label className="admin-field full">Admin notes<textarea name={`notes-${product.id}`} defaultValue={active?.notes??''} maxLength={2000}/></label>
              <label className="admin-field full">Note for Seller Central<textarea key={supplier} name={`vendor-notes-${product.id}`} defaultValue={active?.vendor_id===supplier?active?.vendor_notes??'':''} maxLength={2000}/></label>
              {active && <label className="admin-field full">Reason for changing supplier or terms<textarea name={`replace-${product.id}`} maxLength={2000}/></label>}
            </div>
            {ids.length===1 && active && <button type="button" className="admin-button danger" onClick={()=>setRemoval(active)} disabled={changes.isPending}>Remove assignment</button>}
          </fieldset>
        })}
        {ids.length===1 && Boolean(state.data?.length) && <details className="full">
          <summary>Assignment history</summary>
          <ul>{state.data?.map(item=><li key={item.id}>{item.vendor_name} · {formatPrice(item.supply_price_paise/100)} · {new Date(item.created_at).toLocaleString('en-IN')}
            {item.ended_at ? ` · Ended ${new Date(item.ended_at).toLocaleDateString('en-IN')}` : ' · Active'}
            {item.end_reason && <p>{item.end_reason}</p>}{item.notes ? <p>{item.notes}</p> : null}</li>)}</ul>
        </details>}
        <p className="full">The vendor confirms saleable quantities in Seller Central before future orders can route to them.</p>
      </>}
      <div className="admin-actions full">
        <button type="button" className="admin-button" onClick={removal?()=>{setRemoval(undefined);changes.reset()}:close} disabled={changes.isPending}>Cancel</button>
        <button type="submit" className={removal?'admin-button danger':'admin-button primary'}
          disabled={changes.isPending||(!removal&&(!supplier||!products.data||!state.data||!!vendors.error))}>
          {changes.isPending?'Saving…':removal?'Confirm removal':'Save assignment'}
        </button>
      </div>
    </form>
  </VendorDialog>
}

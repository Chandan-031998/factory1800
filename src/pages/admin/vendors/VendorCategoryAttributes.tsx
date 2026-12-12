import { useState, type FormEvent } from 'react'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { saveVendorCategoryAttribute, vendorCategoryAttributes, vendorQueryKey, type CategoryAttribute } from '../../../services/vendorAdmin'
import type { Json } from '../../../types/database.types'
import { VendorDialog, VendorEmpty, VendorLoading, VendorTable } from './shared'

const inputTypes = {
  text:'Text',long_text:'Long text',integer:'Number',decimal:'Decimal',currency:'Currency',dropdown:'Dropdown',
  multi_select:'Multi-select',radio:'Radio',checkbox:'Checkbox',boolean:'Boolean',date:'Date',colour:'Colour',
  measurement:'Measurement',size:'Size',file:'File upload',
} as const

const flags = {
  is_required:'Required',is_filterable:'Filterable',is_searchable:'Searchable',
  is_variant_attribute:'Variant attribute',is_active:'Active',
} as const

function AttributeEditor({ category, groups, attribute, close }: {
  category: string; groups: { id: string; name: string }[]; attribute: CategoryAttribute | null; close: () => void
}) {
  const client = useQueryClient()
  const [busy,setBusy] = useState(false)
  const [error,setError] = useState('')

  async function save(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const form = new FormData(event.currentTarget)
    setError('')
    setBusy(true)
    try {
      let rules: Json
      try { rules = JSON.parse(String(form.get('rules')||'{}')) as Json }
      catch { throw new Error('Enter validation rules as a valid JSON object.') }
      const choices = String(form.get('options')??'').split('\n').map(line=>line.trim()).filter(Boolean).map(line=>{
        const [value,...label] = line.split('|')
        return { value:value.trim(),label:label.join('|').trim()||value.trim() }
      })
      await saveVendorCategoryAttribute(category,attribute?.id??null,{
        name:String(form.get('name')??''),attribute_key:String(form.get('key')??''),
        input_type:attribute?.input_type??String(form.get('type')),unit:String(form.get('unit')??''),
        group_id:String(form.get('group')??''),display_order:Number(form.get('order')??0),validation_rules:rules,
        ...Object.fromEntries(Object.keys(flags).map(flag=>[flag,form.get(flag)==='on'])),
      },choices)
      await client.invalidateQueries({queryKey:[...vendorQueryKey,'attributes',category]})
      close()
    } catch (problem) {
      setError(problem instanceof Error?problem.message:'Attribute could not be saved.')
      setBusy(false)
    }
  }

  return <VendorDialog title={attribute?'Edit vendor attribute':'Add vendor attribute'} close={close} busy={busy}>
    <form onSubmit={event=>void save(event)}>
      <label className="admin-field">Name<input name="name" defaultValue={attribute?.name} required maxLength={120} /></label>
      <label className="admin-field">Key<input name="key" defaultValue={attribute?.attribute_key} readOnly={Boolean(attribute)}
        pattern="[a-z][a-z0-9_]{0,79}" required maxLength={80} /></label>
      <label className="admin-field">Input type<select name="type" defaultValue={attribute?.input_type??'text'} disabled={Boolean(attribute)}>
        {Object.entries(inputTypes).map(([value,label])=><option value={value} key={value}>{label}</option>)}
      </select></label>
      <label className="admin-field">Group<select name="group" defaultValue={attribute?.group_id??''}>
        <option value="">No group</option>{groups.map(group=><option value={group.id} key={group.id}>{group.name}</option>)}
      </select></label>
      <label className="admin-field">Unit<input name="unit" defaultValue={attribute?.unit??''} maxLength={32} /></label>
      <label className="admin-field">Options<textarea name="options" rows={3} defaultValue={attribute?.options.map(item=>`${item.value} | ${item.label}`).join('\n')} />
        <small>One option per line. Use a vertical bar between the stored value and its label.</small></label>
      <label className="admin-field">Validation rules (JSON)<textarea name="rules" rows={2} defaultValue={JSON.stringify(attribute?.validation_rules??{},null,2)} /></label>
      <label className="admin-field">Display order<input name="order" type="number" min={0} max={2147483647} defaultValue={attribute?.display_order??0} /></label>
      <div className="admin-vendor-actions">{Object.entries(flags).map(([key,label])=><label key={key}>
        <input name={key} type="checkbox" defaultChecked={attribute?.[key as keyof typeof flags]??key==='is_active'} /> {label}
      </label>)}</div>
      {error&&<p role="alert" className="admin-error">{error}</p>}
      <div className="admin-vendor-actions"><button type="button" className="admin-button" onClick={close} disabled={busy}>Cancel</button>
        <button type="submit" className="admin-button primary" disabled={busy}>{busy?'Saving…':'Save attribute'}</button></div>
    </form>
  </VendorDialog>
}

export function VendorCategoryAttributes({ category }: { category: string }) {
  const [editing,setEditing] = useState<CategoryAttribute|null|undefined>(undefined)
  const query = useQuery({queryKey:[...vendorQueryKey,'attributes',category],queryFn:()=>vendorCategoryAttributes(category),retry:false})
  return <section className="admin-panel admin-vendor-panel">
    <header><h2>Vendor product attributes</h2>{query.data&&<button type="button" className="admin-button" onClick={()=>setEditing(null)}>Add attribute</button>}</header>
    {query.isLoading&&<VendorLoading />}
    {query.isError&&<p className="admin-error" role="alert">{query.error.message}</p>}
    {query.data&&(query.data.attributes.length?<VendorTable columns={['Name','Key','Type','Required','Active','Actions']}>
      {query.data.attributes.map(attribute=><tr key={attribute.id}>
        <td>{attribute.name}</td><td>{attribute.attribute_key}</td><td>{inputTypes[attribute.input_type as keyof typeof inputTypes]}</td>
        <td>{attribute.is_required?'Yes':'No'}</td><td>{attribute.is_active?'Yes':'No'}</td>
        <td><button type="button" className="admin-button" onClick={()=>setEditing(attribute)}>Edit attribute</button></td>
      </tr>)}
    </VendorTable>:<VendorEmpty>No vendor attributes are configured for this category.</VendorEmpty>)}
    {editing!==undefined&&query.data&&<AttributeEditor category={category} groups={query.data.groups} attribute={editing}
      close={()=>setEditing(undefined)} />}
  </section>
}

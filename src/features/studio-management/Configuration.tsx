import { newRequestId } from '../../lib/requestId'
import { CommerceSettingsPanel } from '../studio-commerce/AdminCommerce'
import { useState, type FormEvent } from 'react'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { Link } from 'react-router-dom'
import { useAuth } from '../../context/AuthContext'
import { hasAdminMfa } from '../../lib/adminMfa'
import { storageService } from '../../services/storage'
import { DynamicField } from '../custom-studio/Fields'
import { fieldValue, visibleFields, type FieldValue, type FieldValues, type StudioField } from '../custom-studio/config'
import { useStudioConfiguration } from '../custom-studio/api'
import { managementKey, managementPath, studioManagement, type AdminCategory, type FormField, type ProductSettings, type StudioSettings } from './api'
import { money, paise, rupees } from './format'
import { AdminHeader, AdminSection, ErrorText } from './shared'
import { useTask } from './useTask'
import './management.css'

const typeLabels: Record<StudioField['type'], string> = {
  text: 'Text', textarea: 'Long text', number: 'Number', select: 'Dropdown', multiselect: 'Multiple choices', radio: 'Radio',
  checkbox: 'Checkbox', colour: 'Colour picker', date: 'Date', measurement: 'Measurement', file: 'File upload',
}
const categoriesQuery = { queryKey: [...managementKey,'categories'], queryFn: studioManagement.categories }
const formKey = (id: string) => [...managementKey,'form',id]
const blankCategory = (): Omit<AdminCategory,'id'> => ({
  slug:'',label:'',catalogue_category_id:null,subcategories:[],image_path:null,minimum_quantity:1,
  indicative_price_paise:null,production_days:null,sort_order:0,is_active:true,
})
const amount = (value: string) => value.trim() ? paise(value) : null
const integerOrNull = (value: string) => value.trim() ? Number(value) : null
const read = (form: FormData, field: string) => String(form.get(field) ?? '')

export function StudioAdminCategories() {
  const [editing, edit] = useState<AdminCategory | 'new' | null>(null)
  const categories = useQuery(categoriesQuery)
  return <>
    <AdminHeader title="Custom Studio categories"><button type="button" className="admin-button primary" onClick={() => edit('new')}>Add category</button></AdminHeader>
    <ErrorText error={categories.error}/>
    {editing && <CategoryEditor key={editing==='new'?'new':editing.id} category={editing==='new'?undefined:editing} onClose={() => edit(null)}/>}
    {categories.isLoading && <p role="status">Loading categories…</p>}
    {categories.data && <div className="admin-table-wrap"><table className="admin-table"><thead><tr>
      {['Category','Subcategories','Minimum quantity','Indicative price','Production','Order','Status','Actions'].map(label => <th key={label}>{label}</th>)}
    </tr></thead><tbody>{categories.data.map(category => <tr key={category.id}>
      <td className="studio-category-name">{category.image_path && <img src={storageService.publicUrl('category-images',category.image_path)} alt="" loading="lazy"/>}
        <strong>{category.label}</strong></td><td>{category.subcategories.join(', ') || '—'}</td><td>{category.minimum_quantity}</td>
      <td>{money(category.indicative_price_paise)}</td><td>{category.production_days ? `${category.production_days} days` : '—'}</td>
      <td>{category.sort_order}</td><td>{category.is_active?'Active':'Inactive'}</td>
      <td><button type="button" className="admin-button" onClick={() => edit(category)}>Edit {category.label}</button>
        <Link className="admin-button" to={`${managementPath}/forms?category=${category.id}`}>Edit form</Link></td>
    </tr>)}</tbody></table></div>}
  </>
}

function CategoryEditor({ category, onClose }: { category?: AdminCategory; onClose: () => void }) {
  const client = useQueryClient()
  const catalogue = useQuery({ queryKey: [...managementKey,'catalogue-categories'],queryFn:studioManagement.catalogueCategories })
  const current = category ?? blankCategory()
  const [file,setFile] = useState<File>()
  const [remove,setRemove] = useState(false)
  const { busy, error, run } = useTask()
  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const fields = new FormData(event.currentTarget)
    void run(async () => {
      const values: Omit<AdminCategory,'id'> & { id?: string } = {
        id:category?.id,label:read(fields,'label').trim(),slug:read(fields,'slug').trim(),
        catalogue_category_id:read(fields,'catalogue')||null,
        subcategories:[...new Set(read(fields,'subcategories').split(/\r?\n/).map(value=>value.trim()).filter(Boolean))],
        minimum_quantity:Number(read(fields,'minimum')),indicative_price_paise:amount(read(fields,'price')),
        production_days:integerOrNull(read(fields,'duration')),sort_order:Number(read(fields,'order')),
        is_active:fields.has('active'),image_path:remove?null:current.image_path,
      }
      const upload = file ? await studioManagement.uploadCategory(file) : null
      try { await studioManagement.saveCategory({ ...values,image_path:upload??values.image_path }) }
      catch (reason) { if (upload) await studioManagement.clearCategoryUpload(upload).catch(()=>undefined); throw reason }
      await Promise.all([client.invalidateQueries({queryKey:managementKey}),client.invalidateQueries({queryKey:['customisation-configuration']})])
      onClose()
    })
  }
  return <AdminSection title={category ? `Edit ${category.label}` : 'Add category'}>
    <form className="studio-management-form" onSubmit={submit}>
      <div className="studio-management-fields">
        <label>Name<input name="label" required maxLength={120} defaultValue={current.label}/></label>
        <label>URL key<input name="slug" required pattern="[a-z0-9\-]+" maxLength={80} defaultValue={current.slug}/></label>
        <label>Catalogue category<select name="catalogue" defaultValue={current.catalogue_category_id??''}><option value="">Original designs only</option>
          {catalogue.data?.map(item => <option key={item.id} value={item.id}>{item.name}</option>)}</select></label>
        <label>Minimum quantity<input name="minimum" required type="number" min={1} max={100000} defaultValue={current.minimum_quantity}/></label>
        <label>Indicative price (₹)<input name="price" type="number" min={0} step=".01" defaultValue={rupees(current.indicative_price_paise)}/></label>
        <label>Estimated production days<input name="duration" type="number" min={1} max={730} defaultValue={current.production_days??''}/></label>
        <label>Display order<input name="order" required type="number" defaultValue={current.sort_order}/></label>
        <label>Category image<input type="file" accept="image/jpeg,image/png,image/webp" onChange={event=>setFile(event.target.files?.[0])}/></label>
      </div>
      {current.image_path && !remove && <img className="studio-category-edit-image" src={storageService.publicUrl('category-images',current.image_path)} alt="Current category"/>}
      {current.image_path && <label className="studio-manage-check"><input type="checkbox" checked={remove} onChange={event=>setRemove(event.target.checked)}/> Remove current image</label>}
      <label>Subcategories, one per line<textarea name="subcategories" maxLength={6000} defaultValue={current.subcategories.join('\n')}/></label>
      <label className="studio-manage-check"><input type="checkbox" name="active" defaultChecked={current.is_active}/> Active in Custom Studio</label>
      <div className="studio-management-actions"><button className="admin-button primary" disabled={busy} type="submit">Save category</button>
        <button className="admin-button" disabled={busy} type="button" onClick={onClose}>Cancel</button></div>
      <ErrorText error={error??catalogue.error}/>
    </form>
  </AdminSection>
}

export function StudioAdminForms() {
  const categories = useQuery(categoriesQuery)
  const [selected, select] = useState(() => new URLSearchParams(window.location.search).get('category') ?? '')
  const target = categories.data?.find(item => item.id===selected) ?? categories.data?.[0]
  const form = useQuery({queryKey:formKey(target?.id??''),queryFn:()=>studioManagement.form(target!.id),enabled:Boolean(target)})
  return <>
    <AdminHeader title="Form Builder"><Link className="admin-button" to={`${managementPath}/categories`}>Manage categories</Link></AdminHeader>
    <div className="studio-management-form"><label>Category<select value={target?.id??''} onChange={event=>select(event.target.value)}>
      {!target && <option value="">Select a category</option>}{categories.data?.map(item=><option value={item.id} key={item.id}>{item.label}</option>)}
    </select></label></div>
    <ErrorText error={categories.error??form.error}/>
    {form.isFetching && !form.data && <p role="status">Loading form…</p>}
    {target && form.data && <FormEditor key={target.id} category={target} configuration={form.data}/>}
  </>
}

type EditingField = { key: string; field: FormField; options: string; defaultText: string; conditionValue: string }
const editField = (field: FormField): EditingField => ({
  key: newRequestId(),field,
  options: field.options?.map(item=>item.value===item.label?item.value:`${item.value} | ${item.label}`).join('\n')??'',
  defaultText:field.defaultValue===undefined?'':JSON.stringify(field.defaultValue),
  conditionValue:field.visibility?JSON.stringify(field.visibility.value):'',
})
function parseField(edit: EditingField): FormField {
  const opts=edit.options.split(/\r?\n/).map(line=>line.trim()).filter(Boolean).map((line)=>{
    const [value,label]=line.split('|',2).map(part=>part.trim())
    return {value,label:label||value}
  })
  const parse=(value:string,label:string) => {
    try { return JSON.parse(value) as FieldValue } catch {throw new Error(`${edit.field.label || 'New field'} has an invalid ${label}. Use JSON such as "Cotton", true, 10, or ["Cotton","Linen"].`)}
  }
  return {...edit.field,options:opts,
    defaultValue:edit.defaultText.trim()?parse(edit.defaultText,'default value'):undefined,
    visibility:edit.field.visibility?.field?{field:edit.field.visibility.field,value:parse(edit.conditionValue,'condition value')}:undefined,
  }
}

function FormEditor({category,configuration}:{category:AdminCategory;configuration:{published:FormField[];draft:FormField[]|null}}) {
  const client=useQueryClient()
  const [fields,setFields]=useState(()=> (configuration.draft??configuration.published).map(editField))
  const [preview,setPreview]=useState(false)
  const [values,setValues]=useState<Record<FormField['section'],FieldValues>>({design:{},measurements:{}})
  const [notice,setNotice]=useState('')
  const [confirmPublish,setConfirmPublish]=useState(false)
  const {busy,error,run}=useTask()
  function patch(key:string, changed:Partial<EditingField>) {
    setNotice('')
    setFields(previous=>previous.map(item=>item.key===key?{...item,...changed}:item))
  }
  function move(index:number, delta:number) {
    setFields(current=>{
      const next=[...current]
      const [item]=next.splice(index,1)
      next.splice(index+delta,0,item)
      return next
    })
  }
  async function save(publish:boolean) {
    const serialized=fields.map(parseField)
    await studioManagement.saveForm(category.id,serialized,publish)
    await Promise.all([client.invalidateQueries({queryKey:formKey(category.id)}),
      publish?client.invalidateQueries({queryKey:['customisation-configuration']}):undefined])
    setNotice(publish?'Form published.':'Form draft saved.')
    setConfirmPublish(false)
  }
  let previewFields: FormField[] = []
  let previewError: unknown
  if(preview) {
    try { previewFields=fields.map(parseField) } catch (reason) { previewError=reason }
  }
  return <AdminSection title={`${category.label} form`} actions={<button className="admin-button" type="button"
    aria-pressed={preview} onClick={()=>{setPreview(!preview);setValues({design:{},measurements:{}})}}>{preview?'Hide form preview':'Preview customer form'}</button>}>
    <div className="studio-management-form">
      {fields.map((item,index)=>{
        const field=item.field
        const change=(update:Partial<FormField>)=>patch(item.key,{field:{...field,...update}})
        return <fieldset className="studio-builder-field" key={item.key}>
          <legend>{field.label||'New field'}</legend>
          <div className="studio-management-fields">
            <label>Label<input value={field.label} maxLength={120} onChange={event=>change({label:event.target.value})}/></label>
            <label>Field key<input value={field.id} maxLength={64} onChange={event=>change({id:event.target.value})}/></label>
            <label>Input type<select value={field.type} onChange={event=>change({type:event.target.value as StudioField['type']})}>
              {Object.entries(typeLabels).map(([value,label])=><option key={value} value={value}>{label}</option>)}</select></label>
            <label>Section<select value={field.section} onChange={event=>change({section:event.target.value as FormField['section']})}>
              <option value="design">Design</option><option value="measurements">Measurements</option></select></label>
            <label>Placeholder<input value={field.placeholder??''} onChange={event=>change({placeholder:event.target.value})}/></label>
            <label>Description<input value={field.hint??''} onChange={event=>change({hint:event.target.value})}/></label>
          </div>
          {['select','radio','multiselect'].includes(field.type)&&<label>Options, one per line as value or value | label
            <textarea value={item.options} onChange={event=>patch(item.key,{options:event.target.value})}/></label>}
          <details><summary>Defaults, validation and visibility</summary><div className="studio-management-fields">
            <label>Default value (JSON)<input value={item.defaultText} onChange={event=>patch(item.key,{defaultText:event.target.value})}/></label>
            <label>Minimum value<input type="number" step="any" value={field.min??''}
              onChange={event=>change({min:event.target.value===''?undefined:Number(event.target.value)})}/></label>
            <label>Maximum value<input type="number" step="any" value={field.max??''}
              onChange={event=>change({max:event.target.value===''?undefined:Number(event.target.value)})}/></label>
            {(['minLength','maxLength','maxSelections'] as const).map((name,index)=><label key={name}>{['Minimum length','Maximum length','Maximum selections'][index]}
              <input type="number" min={0} value={field.validation?.[name]??''} onChange={event=>{
                const validation={...field.validation};if(event.target.value==='')delete validation[name];else validation[name]=Number(event.target.value)
                change({validation})
              }}/></label>)}
            <label>Validation pattern<input value={field.validation?.pattern??''} onChange={event=>{
              const validation={...field.validation};if(event.target.value)validation.pattern=event.target.value;else delete validation.pattern
              change({validation})
            }}/></label>
            <label>Show when this field<select value={field.visibility?.field??''} onChange={event=>change({
              visibility:event.target.value?{field:event.target.value,value:true}:undefined,
            })}><option value="">Always visible</option>
              {fields.filter(other=>other.key!==item.key&&other.field.id&&other.field.section===field.section&&
                !other.field.visibility&&other.field.type!=='file').map(other=><option key={other.key} value={other.field.id}>{other.field.label||other.field.id}</option>)}
            </select></label>
            {field.visibility && <label>Has this value (JSON)<input value={item.conditionValue} onChange={event=>patch(item.key,{conditionValue:event.target.value})}/></label>}
          </div></details>
          <div className="studio-management-actions">
            <label className="studio-manage-check"><input type="checkbox" checked={Boolean(field.required)} onChange={event=>change({required:event.target.checked})}/> Required</label>
            <label className="studio-manage-check"><input type="checkbox" checked={field.active} onChange={event=>change({active:event.target.checked})}/> Active</label>
            <button className="admin-button" type="button" disabled={index===0||busy} onClick={()=>move(index,-1)}>Move up</button>
            <button className="admin-button" type="button" disabled={index===fields.length-1||busy} onClick={()=>move(index,1)}>Move down</button>
            <button className="admin-button" type="button" disabled={busy} onClick={()=>setFields(fields.filter(entry=>entry.key!==item.key))}>Remove field</button>
          </div>
        </fieldset>
      })}
      <div className="studio-management-actions">
        <button type="button" className="admin-button" disabled={fields.length>=100||busy}
          onClick={()=>setFields([...fields,editField({id:'',label:'',type:'text',section:'design',active:true})])}>Add field</button>
        <button type="button" className="admin-button" disabled={busy} onClick={()=>void run(()=>save(false))}>Save form draft</button>
        {!confirmPublish&&<button type="button" className="admin-button primary" disabled={busy} onClick={()=>setConfirmPublish(true)}>Publish form</button>}
      </div>
      {confirmPublish&&<div className="studio-decision">
        <p>Publish these fields for new requests in {category.label}?</p>
        <div className="studio-management-actions"><button type="button" className="admin-button primary" disabled={busy}
          onClick={()=>void run(()=>save(true))}>Confirm publication</button>
          <button type="button" className="admin-button" disabled={busy} onClick={()=>setConfirmPublish(false)}>Cancel</button></div>
      </div>}
      {notice&&<p role="status">{notice}</p>}<ErrorText error={error}/>
    </div>
    {preview&&<section className="studio-form-preview"><h3>Customer form preview</h3><ErrorText error={previewError}/>
      {(['design','measurements'] as const).map(section=><div key={section}>
        <h4>{section==='design'?'Design preferences':'Measurements'}</h4>
        <div className="studio-management-fields">
          {visibleFields(previewFields.filter(field=>field.section===section&&field.active),values[section]).map((field,index)=>
            field.type==='file'?<p key={index}>{field.label} · File upload</p>:
              <DynamicField key={index} field={{...field,id:`${section}-${field.id}`}} value={fieldValue(field,values[section])}
                onChange={value=>setValues(previous=>({...previous,[section]:{...previous[section],[field.id]:value}}))}/>)}
        </div>
      </div>)}
    </section>}
  </AdminSection>
}

export function StudioAdminSettings() {
  const settings=useQuery({queryKey:[...managementKey,'settings'],queryFn:studioManagement.settings})
  return <><AdminHeader title="Custom Studio settings"/><ErrorText error={settings.error}/>
    {settings.isLoading&&<p role="status">Loading settings…</p>}
    {settings.data&&<SettingsForm settings={settings.data}/>}<CommerceSettingsPanel/></>
}
function SettingsForm({settings}:{settings:StudioSettings}) {
  const client=useQueryClient()
  const {busy,error,run}=useTask()
  const [saved,setSaved]=useState(false)
  function submit(event:FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const form=new FormData(event.currentTarget)
    setSaved(false)
    void run(async()=>{
      await studioManagement.saveSettings({
        id:settings.id,is_active:form.has('active'),max_quantity:Number(read(form,'qty')),max_attachments:Number(read(form,'files')),
        abandon_after_days:Number(read(form,'abandon')),quotation_valid_days:Number(read(form,'validity')),
        default_advance_bps:paise(read(form,'advance')),default_quotation_terms:read(form,'terms'),
      })
      await Promise.all([client.invalidateQueries({queryKey:managementKey}),client.invalidateQueries({queryKey:['customisation-configuration']})])
      setSaved(true)
    })
  }
  return <AdminSection title="Request and quotation defaults">
    <form className="studio-management-form" onSubmit={submit}>
      <label className="studio-manage-check"><input type="checkbox" name="active" defaultChecked={settings.is_active}/> Accept new Custom Studio requests</label>
      <div className="studio-management-fields">
        <label>Maximum request quantity<input name="qty" type="number" min={1} max={100000} defaultValue={settings.max_quantity} required/></label>
        <label>Maximum request files<input name="files" type="number" min={1} max={10} defaultValue={settings.max_attachments} required/></label>
        <label>Clean up inactive request uploads after (days)<input name="abandon" type="number" min={1} max={90} defaultValue={settings.abandon_after_days} required/></label>
        <label>Default quotation validity (days)<input name="validity" type="number" min={1} max={365} defaultValue={settings.quotation_valid_days} required/></label>
        <label>Default advance (%)<input name="advance" type="number" min={0} max={100} step=".01" defaultValue={settings.default_advance_bps/100} required/></label>
      </div>
      <label>Default quotation terms<textarea name="terms" maxLength={6000} defaultValue={settings.default_quotation_terms}/></label>
      <button className="admin-button primary" type="submit" disabled={busy}>Save settings</button>
      {saved&&<p role="status">Settings saved.</p>}<ErrorText error={error}/>
    </form>
  </AdminSection>
}

export function ProductStudioSettings({productId}:{productId:string}) {
  const {session}=useAuth()
  const allowed=hasAdminMfa(session)
  const product=useQuery({queryKey:[...managementKey,'product',productId],queryFn:()=>studioManagement.product(productId),enabled:allowed,retry:false})
  if(!allowed)return null
  return <AdminSection title="Custom Studio settings">
    {product.isLoading&&<p role="status">Loading product settings…</p>}<ErrorText error={product.error}/>
    {product.isSuccess&&<ProductSettingsForm id={productId} saved={product.data}/>}
  </AdminSection>
}
function ProductSettingsForm({id,saved}:{id:string;saved:ProductSettings|null}) {
  const config=useStudioConfiguration(id)
  const categories=useQuery(categoriesQuery)
  const client=useQueryClient()
  const [selection,setSelection]=useState(saved?.category_id??'')
  const [allowed,setAllowed]=useState<string[]|null>(saved?.supported_fields??null)
  const [notice,setNotice]=useState('')
  const {busy,error,run}=useTask()
  const category=selection||categories.data?.find(item=>item.slug===config.data?.productCategory)?.id
  const form=useQuery({queryKey:formKey(category??''),queryFn:()=>studioManagement.form(category!),enabled:Boolean(category)})
  const fields=form.data?.published.filter(item=>item.active&&item.section==='design')??[]
  function submit(event:FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const input=new FormData(event.currentTarget)
    setNotice('')
    void run(async()=>{
      await studioManagement.saveProduct({product_id:id,category_id:selection||null,is_active:input.has('active'),
        minimum_quantity:Number(read(input,'minimum')),additional_price_paise:amount(read(input,'price')),
        fixed_customer_price_paise:amount(read(input,'fixed-price')),
        production_days:integerOrNull(read(input,'duration')),instructions:read(input,'instructions').trim()||null,
        supported_fields:allowed})
      await Promise.all([client.invalidateQueries({queryKey:managementKey}),client.invalidateQueries({queryKey:['customisation-configuration']}),
        client.invalidateQueries({queryKey:['customisation-catalogue']})])
      setNotice('Product customisation settings saved.')
    })
  }
  return <form className="studio-management-form" onSubmit={submit}>
    <label className="studio-manage-check"><input type="checkbox" name="active" defaultChecked={saved?.is_active??true}/> Customisation available</label>
    <div className="studio-management-fields">
      <label>Custom Studio category<select value={selection} onChange={event=>{setSelection(event.target.value);setAllowed(null)}}>
        <option value="">Use catalogue mapping</option>{categories.data?.map(item=><option value={item.id} key={item.id}>{item.label}</option>)}</select></label>
      <label>Minimum quantity<input name="minimum" type="number" min={1} max={100000} required defaultValue={saved?.minimum_quantity??1}/></label>
      <label>Indicative additional price (₹)<input name="price" type="number" min={0} step=".01" defaultValue={rupees(saved?.additional_price_paise)}/></label>
      <label>Fixed customer price before tax (₹)<input name="fixed-price" type="number" min=".01" max="100000000" step=".01"
        defaultValue={rupees(saved?.fixed_customer_price_paise)}/><small>Optional price for one customized product after staff review.</small></label>
      <label>Indicative production days<input name="duration" type="number" min={1} max={730} defaultValue={saved?.production_days??''}/></label>
    </div>
    <label>Customisation instructions<textarea name="instructions" maxLength={2000} defaultValue={saved?.instructions??''}/></label>
    <fieldset className="studio-builder-field"><legend>Supported design fields</legend>
      <label className="studio-manage-check"><input type="checkbox" checked={allowed===null}
        onChange={event=>setAllowed(event.target.checked?null:fields.map(item=>item.id))}/> Use all published fields</label>
      {allowed!==null&&fields.map(item=><label className="studio-manage-check" key={item.id}>
        <input type="checkbox" checked={allowed.includes(item.id)} onChange={event=>setAllowed(event.target.checked?[...allowed,item.id]:allowed.filter(key=>key!==item.id))}/>{item.label}
      </label>)}
      {!category&&<p>Choose a Custom Studio category to configure its fields.</p>}
    </fieldset>
    <button type="submit" className="admin-button primary" disabled={busy}>Save product customisation settings</button>
    {notice&&<p role="status">{notice}</p>}<ErrorText error={error??form.error??categories.error}/>
  </form>
}

import { useState } from 'react'
import { storefrontLink } from '../../lib/storefrontLink'
import { protectedPages } from './editableContent'
import { adminDataService, type AdminRow } from '../../services/adminData'
import type { Json } from '../../types/database.types'

type Editable=Parameters<typeof adminDataService.createResource>[0]
function dateInput(value:unknown) {
  if(typeof value!=='string')return ''
  const date=new Date(value)
  if(Number.isNaN(date.getTime()))return ''
  return new Date(date.getTime()-date.getTimezoneOffset()*60000).toISOString().slice(0,16)
}

export function ContentRecordEditor({resource,row,done}:{resource:Editable;row?:AdminRow;done:()=>void}) {
  const [error,setError]=useState('')
  const [busy,setBusy]=useState(false)
  const [kind,setKind]=useState(String(row?.section_type??'collection'))
  const [discount,setDiscount]=useState(String(row?.discount_type??'percentage'))
  const content=(row?.content??{}) as Record<string,unknown>
  const isCoupon=resource==='coupons'
  const schedule=['coupons','promotions','product_bundles'].includes(resource)
  const text=(key:string)=>String(row?.[key]??'')
  async function save(event:React.FormEvent<HTMLFormElement>) {
    event.preventDefault()
    setBusy(true)
    setError('')
    const form=new FormData(event.currentTarget)
    const read=(key:string)=>String(form.get(key)??'').trim()
    const date=(key:string)=>read(key)?new Date(read(key)).toISOString():null
    const money=(key:string)=>read(key)?Math.round(Number(read(key))*100):null
    try {
      let values:Record<string,Json>
      if(isCoupon) {
        values={code:read('name').toUpperCase(),description:read('description'),discount_type:discount,
          discount_value:discount==='fixed'?money('value'):Number(read('value')),minimum_order_paise:money('minimum')??0,
          maximum_discount_paise:money('maximum'),total_usage_limit:read('limit')?Number(read('limit')):null,
          per_user_limit:Number(read('per_user_limit')||1),starts_at:date('starts_at'),ends_at:date('ends_at'),is_active:form.has('active')}
      } else if(resource==='homepage_sections') {
        const config:Record<string,Json>={copy:read('copy')}
        if(kind==='collection')config.collection=read('collection')
        if(kind==='featured')config.product_ids=read('product_ids').split(/[\s,]+/).filter(Boolean)
        if(kind==='promotion'&&read('url')) {
          const link=storefrontLink(read('url'))
          if(!link)throw new Error('Use a local path or HTTPS link.')
          config.link_url=link;config.link_label=read('link_label')
        }
        values={section_key:read('slug'),section_type:kind,heading:read('name'),content:config,
          sort_order:Number(read('sort_order')||0),is_published:form.has('published')}
      } else if(resource==='navigation_menus') {
        const menu=read('menu')
        const url=storefrontLink(read('url'))
        if(!url||menu==='primary'&&!url.startsWith('/'))throw new Error('Use a local path for primary navigation or HTTPS for footer links.')
        values={menu_key:menu,label:read('name'),url,sort_order:Number(read('sort_order')||0),is_published:form.has('published')}
      } else if(resource==='content_pages') {
        if(protectedPages.has(read('slug')))throw new Error('Edit legal policies in Business and Legal Information.')
        values={slug:read('slug'),title:read('name'),excerpt:read('description'),body:{text:read('body')},is_published:form.has('published')}
      } else if(resource==='faqs') {
        values={question:read('name'),answer:read('body'),category:read('category')||'General',
          sort_order:Number(read('sort_order')||0),is_published:form.has('published')}
      } else if(resource==='product_bundles') {
        values={name:read('name'),slug:read('slug'),description:read('description'),fixed_price_paise:money('amount'),
          starts_at:date('starts_at'),ends_at:date('ends_at'),status:'draft'}
      } else {
        values={name:read('name'),slug:read('slug'),starts_at:date('starts_at'),ends_at:date('ends_at'),is_active:form.has('active')}
      }
      if(row)await adminDataService.updateResource(resource,row.id,values)
      else await adminDataService.createResource(resource,values)
      done()
    } catch(failure) {
      setError(typeof failure==='object'&&failure&&'message' in failure?String(failure.message):'Unable to save record.')
    } finally {
      setBusy(false)
    }
  }
  const orderable=['homepage_sections','navigation_menus','faqs'].includes(resource)
  return <section className="admin-panel"><form className="admin-form" onSubmit={save}>
    <label className="admin-field">{isCoupon?'Coupon code':resource==='faqs'?'Question':'Name / title'}
      <input name="name" defaultValue={text(isCoupon?'code':resource==='faqs'?'question':resource==='homepage_sections'?'heading':
        resource==='navigation_menus'?'label':resource==='content_pages'?'title':'name')} required/>
    </label>
    {['homepage_sections','content_pages','promotions','product_bundles'].includes(resource)&&<label className="admin-field">Slug / key
      <input name="slug" defaultValue={text(resource==='homepage_sections'?'section_key':'slug')} required pattern="[a-z0-9]+(?:[-_][a-z0-9]+)*"/>
    </label>}
    {['coupons','content_pages','product_bundles'].includes(resource)&&<label className="admin-field full">Description
      <input name="description" defaultValue={text(resource==='content_pages'?'excerpt':'description')}/>
    </label>}
    {isCoupon&&<>
      <label className="admin-field">Discount type<select value={discount} onChange={event=>setDiscount(event.target.value)}><option value="percentage">Percentage</option><option value="fixed">Fixed amount (₹)</option></select></label>
      <label className="admin-field">{discount==='fixed'?'Discount amount (₹)':'Discount percentage'}<input name="value" type="number"
        key={discount} min={discount==='fixed'?.01:1} max={discount==='percentage'?100:undefined} step={discount==='fixed'?'.01':'1'}
        defaultValue={text('discount_type')===discount&&row?Number(row.discount_value)/(discount==='fixed'?100:1):undefined} required/></label>
      <label className="admin-field">Minimum order (₹)<input name="minimum" type="number" step=".01" min="0" defaultValue={Number(row?.minimum_order_paise??0)/100}/></label>
      <label className="admin-field">Maximum discount (₹)<input name="maximum" type="number" step=".01" min=".01" defaultValue={row?.maximum_discount_paise?Number(row.maximum_discount_paise)/100:''}/></label>
      <label className="admin-field">Overall usage limit<input name="limit" type="number" min="1" defaultValue={text('total_usage_limit')}/></label>
      <label className="admin-field">Per-customer limit<input name="per_user_limit" type="number" min="1" defaultValue={text('per_user_limit')||1}/></label>
    </>}
    {resource==='homepage_sections'&&<>
      <label className="admin-field">Section type<select value={kind} onChange={event=>setKind(event.target.value)}>
        <option value="collection">Collection</option><option value="featured">Featured products</option><option value="promotion">Promotion</option>
      </select></label>
      <label className="admin-field full">Section copy<textarea name="copy" defaultValue={String(content.copy??'')}/></label>
      {kind==='collection'&&<label className="admin-field">Collection name or slug<input name="collection" defaultValue={String(content.collection??'')} required/></label>}
      {kind==='featured'&&<label className="admin-field full">Product IDs in display order<textarea name="product_ids" defaultValue={Array.isArray(content.product_ids)?content.product_ids.join('\n'):''} required/></label>}
      {kind==='promotion'&&<><label className="admin-field">Link<input name="url" defaultValue={String(content.link_url??'')}/></label>
        <label className="admin-field">Link label<input name="link_label" defaultValue={String(content.link_label??'')}/></label></>}
    </>}
    {resource==='navigation_menus'&&<>
      <label className="admin-field">Menu<select name="menu" defaultValue={text('menu_key')||'primary'}><option value="primary">Primary navigation</option><option value="footer">Footer</option></select></label>
      <label className="admin-field">URL<input name="url" defaultValue={text('url')} required/></label>
    </>}
    {resource==='faqs'&&<label className="admin-field">Category<input name="category" defaultValue={text('category')}/></label>}
    {['content_pages','faqs'].includes(resource)&&<label className="admin-field full">Content<textarea name="body" rows={6}
      defaultValue={resource==='faqs'?text('answer'):String((row?.body as {text?:string}|undefined)?.text??'')} required/></label>}
    {resource==='product_bundles'&&<label className="admin-field">Proposed bundle price (₹)
      <input name="amount" type="number" min=".01" step=".01" defaultValue={row?.fixed_price_paise?Number(row.fixed_price_paise)/100:''}/>
    </label>}
    {schedule&&<>
      <label className="admin-field">Starts<input name="starts_at" type="datetime-local" defaultValue={dateInput(row?.starts_at)} required={resource!=='product_bundles'}/></label>
      <label className="admin-field">Ends<input name="ends_at" type="datetime-local" defaultValue={dateInput(row?.ends_at)} required={resource!=='product_bundles'}/></label>
    </>}
    {orderable&&<label className="admin-field">Display order<input name="sort_order" type="number" min="0" defaultValue={text('sort_order')||0}/></label>}
    {['homepage_sections','navigation_menus','content_pages','faqs'].includes(resource)&&<label className="admin-check full">
      <input name="published" type="checkbox" defaultChecked={row?.is_published===true}/>Published
    </label>}
    {['coupons','promotions'].includes(resource)&&<label className="admin-check full"><input name="active" type="checkbox" defaultChecked={row?.is_active===true}/>Active</label>}
    {error&&<p className="admin-error full" role="alert">{error}</p>}
    <button className="admin-button primary" disabled={busy}>{busy?'Saving…':'Save'}</button>
    <button className="admin-button" type="button" onClick={done}>Close</button>
  </form></section>
}

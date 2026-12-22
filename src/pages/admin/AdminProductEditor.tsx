import { newRequestId } from '../../lib/requestId'
/* eslint-disable react-hooks/set-state-in-effect */
import { useEffect, useLayoutEffect, useRef, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Link, useNavigate, useParams, useSearchParams } from 'react-router-dom'
import { AlertCircle, ArrowLeft, Bold, Check, ChevronDown, Eye, GripVertical, ImagePlus, Italic, Link2, List, LoaderCircle, Plus, RefreshCw, Save, Star, Trash2, UploadCloud, X } from 'lucide-react'
import { requireSupabase } from '../../lib/supabase'
import { storageService } from '../../services/storage'
import { useAuth } from '../../context/AuthContext'
import { productAdminService, type CatalogueOption, type ProductEditorDetail, type ProductImageRow, type ProductInput, type ProductStatus, type VariantInput } from '../../services/productAdmin'
import type { Json } from '../../types/database.types'

type EditorVariant=VariantInput&{key:string;reserved:number;colourName:string}
type PendingImage={id:string;file:File;url:string;alt:string}
type FormState={name:string;slug:string;shortDescription:string;description:string;care:string;externalId:string;categoryId:string;subcategoryId:string;fabricId:string;occasionId:string;colourName:string;collectionIds:string[];status:ProductStatus;featured:boolean;isNew:boolean;bestseller:boolean;sponsored:boolean;countryOfOrigin:string;importerName:string;importerDetails:string;seoTitle:string;seoDescription:string;specifications:Record<string,string|boolean>;matchingIds:string[];variants:EditorVariant[]}
type Errors=Record<string,string>
type EditorSnapshot = { form: FormState; images: ProductImageRow[] }
type EditorDraft = EditorSnapshot & { slugTouched: boolean; pending: PendingImage[] }

const editorDrafts = new Map<string, EditorDraft>()

function readEditorDraft(key: string): EditorDraft | undefined {
  const current = editorDrafts.get(key)
  if (current) return current
  try {
    const raw = sessionStorage.getItem(key)
    if (!raw) return
    const draft = JSON.parse(raw) as Omit<EditorDraft, 'pending'>
    if (Array.isArray(draft?.form?.variants) && Array.isArray(draft.images)) return { ...draft, pending: [] }
  } catch {
    // Form edits still survive navigation in memory when session storage is unavailable.
  }
}

function storeEditorDraft(key: string, draft?: EditorDraft) {
  if (draft) editorDrafts.set(key, draft)
  else {
    editorDrafts.get(key)?.pending.forEach(image => URL.revokeObjectURL(image.url))
    editorDrafts.delete(key)
  }
  try {
    if (draft) {
      const { form, images, slugTouched } = draft
      sessionStorage.setItem(key, JSON.stringify({ form, images, slugTouched }))
    } else sessionStorage.removeItem(key)
  } catch {
    // The in-memory copy remains available until the tab reloads.
  }
}

const newVariant=(key=newRequestId()):EditorVariant=>({key,sku:'',title:'Default',colour_id:null,colourName:'',size_id:null,selling_price_paise:0,original_price_paise:null,weight_grams:null,attributes:{},is_active:true,quantity_on_hand:0,reorder_level:3,reserved:0})
const emptyForm=():FormState=>({name:'',slug:'',shortDescription:'',description:'',care:'',externalId:'',categoryId:'',subcategoryId:'',fabricId:'',occasionId:'',colourName:'',collectionIds:[],status:'draft',featured:false,isNew:false,bestseller:false,sponsored:false,countryOfOrigin:'',importerName:'',importerDetails:'',seoTitle:'',seoDescription:'',specifications:{},matchingIds:[],variants:[newVariant()]})
const specs:Record<string,string[]>= {sarees:['Fabric','Colour','Weaving type','Pattern','Saree length','Saree width','Border type','Blouse piece included','Blouse piece length','Occasion'],blouses:['Fabric','Colour','Size','Bust measurement','Sleeve type','Neck design','Padded','Closure type'],jewellery:['Material','Colour','Finish','Weight','Dimensions','Set contents'],accessories:['Material','Colour','Dimensions','Closure type','Set contents'],'saree-essentials':['Fabric','Colour','Size','Length','Waist range']}
const slugify=(value:string)=>value.toLowerCase().trim().replace(/[^a-z0-9]+/g,'-').replace(/^-|-$/g,'')

function getSkuPrefix(form: FormState, categories: CatalogueOption[]) {
  const category = categories.find(item => item.id === form.categoryId)
  if (!category || !form.name.trim()) return ''
  const name = slugify(form.name.normalize('NFKD').replace(/\p{M}/gu, '')) || form.slug
  const productCode = name.slice(0, 32).replace(/-$/, '')
  return productCode ? `${category.slug}-${productCode}`.toUpperCase() : ''
}

function getVariantSku(variant: EditorVariant, prefix: string) {
  if (variant.id || variant.sku.trim() || !prefix) return variant.sku
  const suffix = variant.key.replaceAll('-', '').slice(0, 12).toUpperCase()
  return `${prefix}-${suffix}`
}

const asRecord=(value:Json):Record<string,Json|undefined>=>value&&typeof value==='object'&&!Array.isArray(value)?value:{}
const sanitize=(value:string)=>{const parsed=new DOMParser().parseFromString(value,'text/html'),allowed=new Set(['P','BR','STRONG','B','EM','I','UL','OL','LI','A']);parsed.body.querySelectorAll('*').forEach(element=>{if(!allowed.has(element.tagName)){element.replaceWith(...Array.from(element.childNodes));return}Array.from(element.attributes).forEach(attribute=>{if(element.tagName!=='A'||attribute.name!=='href')element.removeAttribute(attribute.name)});if(element.tagName==='A'&&!/^(https?:|mailto:|\/)/i.test(element.getAttribute('href')??''))element.removeAttribute('href')});return parsed.body.innerHTML.trim()}

function fromDetail(detail:ProductEditorDetail,categories:CatalogueOption[],colours:CatalogueOption[]):FormState{const metadata=asRecord(detail.product.metadata),selected=categories.find(item=>item.id===detail.product.category_id);return{name:detail.product.name,slug:detail.product.slug,shortDescription:String(metadata.short_description??''),description:detail.product.description,care:detail.product.care_instructions??'',externalId:detail.product.external_id??'',categoryId:selected?.parent_id??detail.product.category_id,subcategoryId:selected?.parent_id?selected.id:'',fabricId:detail.product.fabric_id??'',occasionId:detail.product.occasion_id??'',colourName:colours.find(item=>item.id===detail.product.primary_colour_id)?.name??'',collectionIds:detail.collectionIds,status:detail.product.status,featured:detail.product.is_featured,isNew:detail.product.is_new,bestseller:detail.product.is_bestseller,sponsored:metadata.sponsored_listing===true,countryOfOrigin:String(metadata.country_of_origin??''),importerName:String(metadata.importer_name??''),importerDetails:String(metadata.importer_details??''),seoTitle:detail.product.seo_title??'',seoDescription:detail.product.seo_description??'',specifications:(metadata.specifications&&typeof metadata.specifications==='object'&&!Array.isArray(metadata.specifications)?metadata.specifications:{}) as Record<string,string|boolean>,matchingIds:detail.matches.map(item=>item.matching_product_id),variants:detail.variants.map(variant=>{const stock=detail.inventory.find(item=>item.variant_id===variant.id);return{...variant,title:variant.title??'',key:variant.id,colourName:colours.find(item=>item.id===variant.colour_id)?.name??'',quantity_on_hand:stock?.quantity_on_hand??0,reorder_level:stock?.reorder_level??0,reserved:stock?.quantity_reserved??0}})}}

import { CatalogueSourceAndSupplier } from './vendors/CatalogueSource'
import { ProductStudioSettings } from '../../features/studio-management/Configuration'

export default function AdminProductEditor(){
  const {id}=useParams()
  const {user}=useAuth()
  const [params]=useSearchParams()
  const sourceParam=params.get('dataset')
  const suggestedSubmission=sourceParam&&/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(sourceParam)?sourceParam:undefined
  if (!user || !id) return null
  const draftKey = `factory1800:admin-product:v1:${user.id}:${id}${id === 'new' && suggestedSubmission ? `:${suggestedSubmission}` : ''}`
  return <ProductEditor key={draftKey} id={id} draftKey={draftKey} suggestedSubmission={suggestedSubmission}/>
}

function ProductEditor({id,draftKey,suggestedSubmission}:{id:string;draftKey:string;suggestedSubmission?:string}){
  const isNew=id==='new',navigate=useNavigate(),client=useQueryClient()
  const [form,setForm]=useState<FormState>(emptyForm),[snapshot,setSnapshot]=useState<EditorSnapshot|null>(null),[images,setImages]=useState<ProductImageRow[]>([]),[pending,setPending]=useState<PendingImage[]>([]),[errors,setErrors]=useState<Errors>({}),[message,setMessage]=useState<{kind:'success'|'error';text:string}|null>(null),[progress,setProgress]=useState<{done:number;total:number}|null>(null),[slugTouched,setSlugTouched]=useState(false)
  const options=useQuery({queryKey:['admin','product-options'],queryFn:productAdminService.options})
  const detail=useQuery({queryKey:['admin','product-editor',id],queryFn:()=>productAdminService.detail(id!),enabled:!isNew&&Boolean(id)})
  const stockVariant=detail.data?.variants[0]?.id
  const managedStock=useQuery({queryKey:['admin','managed-variant-stock',stockVariant],enabled:Boolean(stockVariant),retry:false,queryFn:async()=>{
    const {data,error}=await requireSupabase().rpc('catalog_vendor_manages_stock',{variant:stockVariant!})
    if(error?.code==='PGRST202') return false
    if(error) throw new Error(error.message)
    return data===true
  }})
  const related=useQuery({queryKey:['admin','product-matches',id],queryFn:()=>productAdminService.searchableProducts(isNew?undefined:id)})
  useEffect(()=>{
    if(snapshot||!options.data||(!isNew&&!detail.data))return
    const next = {
      form: detail.data ? fromDetail(detail.data,options.data.categories,options.data.colours) : form,
      images: detail.data?.images ?? [],
    }
    const draft = readEditorDraft(draftKey)
    if(draft){
      const variants=draft.form.variants.map(variant=>variant.key==='default'?{...variant,key:form.variants[0].key}:variant)
      setForm({...draft.form,variants})
      if(isNew&&variants[0])next.form={...next.form,variants:[{...next.form.variants[0],key:variants[0].key}]}
    }else setForm(next.form)
    setImages(draft?.images ?? next.images)
    setPending(draft?.pending ?? [])
    setSlugTouched(draft?.slugTouched ?? false)
    setSnapshot(next)
  },[detail.data,draftKey,form,isNew,options.data,snapshot])
  const skuPrefix=getSkuPrefix(form,options.data?.categories??[])
  const dirty=Boolean(snapshot)&&(pending.length>0||JSON.stringify({form,images})!==JSON.stringify(snapshot))
  useLayoutEffect(()=>{
    if(snapshot)storeEditorDraft(draftKey,dirty?{form,images,pending,slugTouched}:undefined)
  },[dirty,draftKey,form,images,pending,slugTouched,snapshot])
  useEffect(()=>{const handler=(event:BeforeUnloadEvent)=>{if(dirty){event.preventDefault();event.returnValue=''}};window.addEventListener('beforeunload',handler);return()=>window.removeEventListener('beforeunload',handler)},[dirty])
  const save=useMutation({
    mutationFn:async(requested:ProductStatus)=>{
      const variants=form.variants.map(variant=>({...variant,sku:getVariantSku(variant,skuPrefix)}))
      const invalid=validate({...form,variants},requested,images.length+pending.length)
      if(Object.keys(invalid).length){
        setErrors(invalid)
        requestAnimationFrame(()=>document.querySelector<HTMLElement>('[data-invalid="true"]')?.scrollIntoView({behavior:'smooth',block:'center'}))
        throw new Error('Review the highlighted fields before saving.')
      }
      setErrors({})
      setMessage(null)
      const colourIds=new Map<string,string|null>()
      const resolveColour=async(value:string)=>{
        const key=value.trim().toLocaleLowerCase()
        if(!key)return null
        if(!colourIds.has(key))colourIds.set(key,await productAdminService.resolveColour(value))
        return colourIds.get(key)??null
      }
      const primaryColourId=await resolveColour(form.colourName)
      const variantsWithColours:EditorVariant[]=[]
      for(const variant of variants)variantsWithColours.push({...variant,colour_id:await resolveColour(variant.colourName)})
      const metadata=asRecord(detail.data?.product.metadata??{})
      const input:ProductInput={id:isNew?undefined:id,category_id:form.subcategoryId||form.categoryId,fabric_id:form.fabricId||null,occasion_id:form.occasionId||null,primary_colour_id:primaryColourId,name:form.name.trim(),slug:slugify(form.slug),description:sanitize(form.description),care_instructions:form.care.trim()||null,status:requested,external_id:form.externalId.trim()||null,seo_title:form.seoTitle.trim()||null,seo_description:form.seoDescription.trim()||null,is_featured:form.featured,is_new:form.isNew,is_bestseller:form.bestseller,metadata:{...metadata,sponsored_listing:form.sponsored,country_of_origin:form.countryOfOrigin.trim(),importer_name:form.importerName.trim(),importer_details:form.importerDetails.trim(),short_description:form.shortDescription.trim(),specifications:form.specifications}}
      const target=id&&!isNew?id:newRequestId()
      const version=detail.data?.product.updated_at??null
      const prepared=variantsWithColours.map(variant=>({
        ...variant,expected_quantity:snapshot?.form.variants.find(initial=>initial.id===variant.id)?.quantity_on_hand??null,
      }))
      if(pending.length)setProgress({done:0,total:pending.length})
      const savedId=await productAdminService.saveEditor(target,input,version,prepared,form.collectionIds,form.matchingIds,
        images,pending.map(image=>({file:image.file,altText:image.alt})),(done,total)=>setProgress({done,total}))
      return {savedId,savedForm:{...form,status:requested,variants:variantsWithColours}}
    },
    onSuccess:async ({savedId,savedForm})=>{
      setProgress(null)
      setMessage({kind:'success',text:'Product changes saved successfully.'})
      await Promise.all([client.invalidateQueries({queryKey:['admin','products']}),client.invalidateQueries({queryKey:['products']}),client.invalidateQueries({queryKey:['admin','product-options']})])
      if(isNew){
        storeEditorDraft(draftKey)
        navigate(`/admin/products/${savedId}/edit${suggestedSubmission?`?dataset=${suggestedSubmission}`: ''}`,{replace:true})
      }else{
        const fresh=await detail.refetch()
        const currentOptions=client.getQueryData<Awaited<ReturnType<typeof productAdminService.options>>>(['admin','product-options'])
        const next=fresh.data&&currentOptions&&!fresh.isError
          ? {form:fromDetail(fresh.data,currentOptions.categories,currentOptions.colours),images:fresh.data.images}
          : {form:savedForm,images}
        storeEditorDraft(draftKey)
        setForm(next.form)
        setImages(next.images)
        setPending([])
        setSnapshot(next)
      }
    },
    onError:reason=>{setProgress(null);setMessage({kind:'error',text:errorMessage(reason)})}
  })
  if((!options.data&&options.error)||(!detail.data&&detail.error))return <div className="admin-product-editor-error"><AlertCircle/><h1>Product editor unavailable</h1><p>{(options.error??detail.error)?.message}</p><button className="admin-button" onClick={()=>window.location.reload()}><RefreshCw/>Retry</button></div>
  if(!options.data||!snapshot)return <Skeleton/>
  const discard=()=>{
    if(dirty&&!window.confirm('Discard unsaved product changes?'))return
    storeEditorDraft(draftKey)
    navigate('/admin/products')
  }
  const imageReviewRequired=detail.data?.product.external_id==='F18-023'&&detail.data.images.some(image=>image.storage_path.startsWith('demo/'))
  const refreshImages=async()=>{
    if(isNew)return
    const fresh=await detail.refetch()
    if(!fresh.isSuccess)return
    const nextImages=fresh.data.images
    const currentImages=new Map(images.map(image=>[image.id,image]))
    const previousAlt=new Map(snapshot.images.map(image=>[image.id,image.alt_text]))
    const orderChanged=JSON.stringify(images.map(image=>image.id))!==JSON.stringify(snapshot.images.map(image=>image.id))
    const updated=nextImages.map(image=>{
      const current=currentImages.get(image.id)
      return current&&current.alt_text!==previousAlt.get(image.id)?{...image,alt_text:current.alt_text}:image
    })
    if(orderChanged){
      const order=new Map(images.map((image,index)=>[image.id,index]))
      updated.sort((a,b)=>(order.get(a.id)??images.length)-(order.get(b.id)??images.length))
    }
    setImages(updated)
    setSnapshot({...snapshot,images:nextImages})
    void client.invalidateQueries({queryKey:['products']})
  }
  return <ProductForm skuPrefix={skuPrefix} suggestedSubmission={suggestedSubmission} isNew={isNew} vendorStock={managedStock.data===true} productId={isNew?undefined:id} form={form} setForm={setForm} images={images} setImages={setImages} pending={pending} setPending={setPending} errors={errors} message={message} progress={progress} saving={save.isPending} dirty={dirty} imageReviewRequired={imageReviewRequired} options={options.data} related={related.data??[]} slugTouched={slugTouched} setSlugTouched={setSlugTouched} onSave={status=>save.mutate(status)} onDiscard={discard} refreshImages={refreshImages}/>
}

type Props={skuPrefix:string;isNew:boolean;suggestedSubmission?:string;vendorStock?:boolean;productId?:string;form:FormState;setForm:React.Dispatch<React.SetStateAction<FormState>>;images:ProductImageRow[];setImages:React.Dispatch<React.SetStateAction<ProductImageRow[]>>;pending:PendingImage[];setPending:React.Dispatch<React.SetStateAction<PendingImage[]>>;errors:Errors;message:{kind:'success'|'error';text:string}|null;progress:{done:number;total:number}|null;saving:boolean;dirty:boolean;imageReviewRequired:boolean;options:Awaited<ReturnType<typeof productAdminService.options>>;related:Array<{id:string;name:string;slug:string;status:ProductStatus;category_id:string}>;slugTouched:boolean;setSlugTouched:(value:boolean)=>void;onSave:(status:ProductStatus)=>void;onDiscard:()=>void;refreshImages:()=>Promise<void>}

export function ProductForm(p:Props){
  const {form,setForm,images,setImages,pending,setPending,errors,options,related}=p,[preview,setPreview]=useState<string|null>(null),[search,setSearch]=useState(''),[dragged,setDragged]=useState<string|null>(null)
  const [imageError,setImageError]=useState('')
  const imageAction=async(action:()=>Promise<unknown>)=>{
    setImageError('')
    try{await action();await p.refreshImages()}catch(failure){setImageError(errorMessage(failure))}
  }
  const update=<K extends keyof FormState>(key:K,value:FormState[K])=>setForm(current=>({...current,[key]:value}))
  const parents=options.categories.filter(item=>!item.parent_id),children=options.categories.filter(item=>item.parent_id===form.categoryId),selected=options.categories.find(item=>item.id===(form.subcategoryId||form.categoryId)),fields=specs[selected?.slug??'']??[]
  const wedding=options.collections.find(item=>/wedding|bridal/.test(item.slug)),festive=options.collections.find(item=>/festive/.test(item.slug))
  const addFiles=(files:FileList|null)=>{if(!files)return;const next:Array<PendingImage>=[];for(const file of Array.from(files)){if(!['image/jpeg','image/png','image/webp','image/avif'].includes(file.type)||file.size>10*1024*1024)continue;next.push({id:newRequestId(),file,url:URL.createObjectURL(file),alt:file.name.replace(/\.[^.]+$/,'').replace(/[-_]+/g,' ')})}setPending(current=>[...current,...next])}
  const toggleCollection=(id:string|undefined,on:boolean)=>{if(id)update('collectionIds',on?Array.from(new Set([...form.collectionIds,id])):form.collectionIds.filter(item=>item!==id))}
  const reorder=(target:string)=>{if(!dragged||dragged===target)return;const next=[...images],from=next.findIndex(image=>image.id===dragged),to=next.findIndex(image=>image.id===target);if(from<0||to<0)return;const [moved]=next.splice(from,1);next.splice(to,0,moved);setImages(next.map((image,sort_order)=>({...image,sort_order})));setDragged(null)}
  const visibleMatches=related.filter(item=>item.name.toLowerCase().includes(search.toLowerCase())).slice(0,12)
  return <div className="admin-product-editor">
    <header className="admin-product-editor__header"><div className="admin-product-editor__title"><button className="admin-icon-button" onClick={p.onDiscard} disabled={p.saving} aria-label="Back to products"><ArrowLeft/></button><div><h1>{p.isNew?'Add product':`Edit ${form.name||'product'}`}</h1><p>{p.dirty?<><span className="admin-unsaved-dot"/>Unsaved changes</>:'All changes saved'}</p></div></div><div className="admin-product-editor__actions">{!p.isNew&&form.slug&&<Link className="admin-button" to={`/products/${form.slug}`} target="_blank"><Eye/>Preview</Link>}<button className="admin-button" disabled={p.saving} onClick={()=>p.onSave('draft')}><Save/>Save draft</button><button className="admin-button primary" disabled={p.saving} onClick={()=>p.onSave(form.status==='archived'?'archived':'published')}>{p.saving?<LoaderCircle className="admin-spin"/>:<Check/>}{p.isNew||form.status!=='published'?'Publish product':'Save changes'}</button></div></header>
    {p.imageReviewRequired&&<div className="admin-product-message warning" role="alert"><AlertCircle/><span>Image review required: this demonstration product uses photographs shared with unrelated products. Replace them only with verified photographs belonging to Vermilion Bridal Kanjivaram.</span></div>}{p.message&&<div className={`admin-product-message ${p.message.kind}`} role="status">{p.message.kind==='success'?<Check/>:<AlertCircle/>}{p.message.text}</div>}{p.progress&&<div className="admin-upload-progress"><span style={{width:`${p.progress.done/p.progress.total*100}%`}}/><p>Uploading image {p.progress.done} of {p.progress.total}</p></div>}
    <div className="admin-product-editor__layout" inert={p.saving}><main>
      <Card title="Basic information" description="The essential details customers use to understand this product."><div className="admin-editor-fields two"><Field label="Product name" required error={errors.name}><input data-invalid={Boolean(errors.name)} value={form.name} onChange={event=>{update('name',event.target.value);if(!p.slugTouched)update('slug',slugify(event.target.value))}}/></Field><Field label="Product slug" required error={errors.slug}><div className="admin-input-prefix"><span>/products/</span><input data-invalid={Boolean(errors.slug)} value={form.slug} onChange={event=>{p.setSlugTouched(true);update('slug',slugify(event.target.value))}}/></div></Field><Field label="Short description" full help={`${form.shortDescription.length}/240 characters`}><textarea rows={3} maxLength={240} value={form.shortDescription} onChange={event=>update('shortDescription',event.target.value)}/></Field><Field label="Full description" full required error={errors.description}><RichText value={form.description} invalid={Boolean(errors.description)} onChange={value=>update('description',value)}/></Field></div></Card>
      <Card title="Product images" description="Use original photographs belonging to this product. Drag existing images to reorder them."><label className="admin-product-dropzone" onDragOver={event=>event.preventDefault()} onDrop={event=>{event.preventDefault();addFiles(event.dataTransfer.files)}}><UploadCloud/><span><strong>Drag and drop product images</strong><small>JPEG, PNG, WebP or AVIF · maximum 10 MB each</small></span><b>Browse files</b><input hidden type="file" multiple accept="image/jpeg,image/png,image/webp,image/avif" onChange={event=>addFiles(event.target.files)}/></label>{(errors.images||imageError)&&<p role="alert" className="admin-inline-error"><AlertCircle/>{errors.images||imageError}</p>}<div className="admin-product-image-grid">{images.map(image=><article className="admin-product-image-card" key={image.id} draggable onDragStart={()=>setDragged(image.id)} onDragOver={event=>event.preventDefault()} onDrop={()=>reorder(image.id)}><div className="admin-product-image-card__media"><img src={storageService.publicUrl('product-images',image.storage_path)} alt={image.alt_text}/>{image.is_primary&&<span><Star/>Primary</span>}</div><div className="admin-product-image-card__toolbar"><button onClick={()=>setPreview(storageService.publicUrl('product-images',image.storage_path))} aria-label="Preview image"><Eye/></button><label aria-label="Replace image"><RefreshCw/><input hidden type="file" accept="image/jpeg,image/png,image/webp,image/avif" onChange={async event=>{const file=event.target.files?.[0];if(file){await imageAction(()=>productAdminService.replaceImage(image,file))}}}/></label><button className="drag-handle" aria-label="Drag to reorder"><GripVertical/></button><button className="danger" onClick={async()=>{if(window.confirm('Delete this product image?')){await imageAction(()=>productAdminService.removeImage(image))}}} aria-label="Delete image"><Trash2/></button></div><input aria-label="Image alt text" value={image.alt_text} onChange={event=>setImages(current=>current.map(item=>item.id===image.id?{...item,alt_text:event.target.value}:item))}/>{form.variants.some(variant=>variant.id)&&<label>Image gallery<select value={image.variant_id??''}
        onChange={event=>setImages(current=>current.map(item=>item.id===image.id?{...item,variant_id:event.target.value||null}:item))}>
        <option value="">All variants</option>
        {form.variants.filter(variant=>variant.id).map(variant=><option key={variant.id} value={variant.id}>{variant.sku||variant.title}</option>)}
      </select></label>}{!image.is_primary&&!image.variant_id&&<button className="admin-image-primary-action" onClick={async()=>{await imageAction(()=>productAdminService.setPrimaryImage(image.product_id,image.id))}}>Set as primary</button>}</article>)}{pending.map(image=><article className="admin-product-image-card is-pending" key={image.id}><div className="admin-product-image-card__media"><img src={image.url} alt={image.alt}/><span>Ready to upload</span></div><div className="admin-product-image-card__toolbar"><button onClick={()=>setPreview(image.url)}><Eye/></button><button className="danger" onClick={()=>{URL.revokeObjectURL(image.url);setPending(current=>current.filter(item=>item.id!==image.id))}}><X/></button></div><input value={image.alt} onChange={event=>setPending(current=>current.map(item=>item.id===image.id?{...item,alt:event.target.value}:item))}/></article>)}<label className="admin-add-image-card"><ImagePlus/><strong>Add more images</strong><span>Choose files</span><input hidden type="file" multiple accept="image/jpeg,image/png,image/webp,image/avif" onChange={event=>addFiles(event.target.files)}/></label></div></Card>
      <Card title="Pricing" description="Prices are stored and validated in Indian rupees."><div className="admin-editor-fields three"><Field label="Selling price" required error={errors.price}><Money value={form.variants[0]?.selling_price_paise??0} onChange={value=>variantUpdate(setForm,form.variants[0]?.key,{selling_price_paise:value??0})}/></Field><Field label="Original price"><Money nullable value={form.variants[0]?.original_price_paise??null} onChange={value=>variantUpdate(setForm,form.variants[0]?.key,{original_price_paise:value})}/></Field><Field label="Discount"><input readOnly value={discount(form.variants[0])}/></Field></div><p className="admin-card-footnote">GST uses configured checkout tax rules. Cost price is not stored by the current catalogue schema.</p></Card>
      <Card title="Inventory" description={p.vendorStock?'Available quantities are confirmed by the assigned vendor.':'Reserved stock comes from active orders.'}><div className="admin-editor-fields three"><Field label="SKU" required error={errors.sku} help={p.isNew ? "Generated from the product name and category. You can edit it." : undefined}><input data-invalid={Boolean(errors.sku)} value={form.variants[0]?getVariantSku(form.variants[0],p.skuPrefix):''} onChange={event=>variantUpdate(setForm,form.variants[0]?.key,{sku:event.target.value.toUpperCase()})}/></Field><Field label="Stock quantity"><input type="number" readOnly={p.vendorStock} min={form.variants[0]?.reserved??0} value={form.variants[0]?.quantity_on_hand??0} onChange={event=>variantUpdate(setForm,form.variants[0]?.key,{quantity_on_hand:Math.max(Number(event.target.value),form.variants[0]?.reserved??0)})}/></Field><Field label="Available stock"><input readOnly value={Math.max((form.variants[0]?.quantity_on_hand??0)-(form.variants[0]?.reserved??0),0)}/></Field><Field label="Reserved stock"><input readOnly value={form.variants[0]?.reserved??0}/></Field><Field label="Low-stock threshold"><input type="number" min="0" value={form.variants[0]?.reorder_level??0} onChange={event=>variantUpdate(setForm,form.variants[0]?.key,{reorder_level:Math.max(Number(event.target.value),0)})}/></Field><Field label="Stock status"><input readOnly value={stock(form.variants[0])}/></Field><Field label="Shipping weight (g)"><input type="number" min="1" max="100000000" value={form.variants[0]?.weight_grams??''} onChange={event=>variantUpdate(setForm,form.variants[0]?.key,{weight_grams:event.target.value?Number(event.target.value):null})}/></Field></div></Card>
      <details className="admin-editor-card admin-editor-details" open>
        <summary><span><strong>Product variants</strong><small>Add colour or size choices only when needed.</small></span><ChevronDown/></summary>
        <div className="admin-variant-table-wrap"><table className="admin-variant-table">
          <thead><tr><th>Variant</th><th>Colour</th><th>Size</th><th>SKU</th><th>Price</th><th>Stock</th><th/></tr></thead>
          <tbody>{form.variants.map((variant,index)=><tr key={variant.key}>
            <td><input value={variant.title} onChange={event=>variantUpdate(setForm,variant.key,{title:event.target.value})}/></td>
            <td><input placeholder="Type colour" value={variant.colourName} onChange={event=>variantUpdate(setForm,variant.key,{colourName:event.target.value})}/></td>
            <td><select value={variant.size_id??''} onChange={event=>variantUpdate(setForm,variant.key,{size_id:event.target.value||null})}><option value="">No size</option>{options.sizes.map(item=><option key={item.id} value={item.id}>{item.name}</option>)}</select></td>
            <td><input aria-label={`Variant ${index+1} SKU`} value={getVariantSku(variant,p.skuPrefix)} onChange={event=>variantUpdate(setForm,variant.key,{sku:event.target.value.toUpperCase()})}/></td>
            <td><Money value={variant.selling_price_paise} onChange={value=>variantUpdate(setForm,variant.key,{selling_price_paise:value??0})}/></td>
            <td><input type="number" readOnly={p.vendorStock} min={variant.reserved} value={variant.quantity_on_hand} onChange={event=>variantUpdate(setForm,variant.key,{quantity_on_hand:Math.max(Number(event.target.value),variant.reserved)})}/></td>
            <td><button disabled={form.variants.length===1} onClick={()=>update('variants',form.variants.filter(item=>item.key!==variant.key))}><Trash2/></button></td>
          </tr>)}</tbody>
        </table></div>
        <button className="admin-button" onClick={()=>update('variants',[...form.variants,newVariant()])}><Plus/>Add variant</button>
      </details>
      {fields.length>0&&<Card title="Product specifications" description={`Fields shown for ${selected?.name}.`}><div className="admin-editor-fields two">{fields.map(label=>{const key=slugify(label);return /included|padded/.test(key)?<label className="admin-check-row" key={key}><input type="checkbox" checked={Boolean(form.specifications[key])} onChange={event=>update('specifications',{...form.specifications,[key]:event.target.checked})}/>{label}</label>:<Field label={label} key={key}><input value={String(form.specifications[key]??'')} onChange={event=>update('specifications',{...form.specifications,[key]:event.target.value})}/></Field>})}<Field label="Care instructions" full><textarea rows={4} value={form.care} onChange={event=>update('care',event.target.value)}/></Field></div></Card>}
      <details className="admin-editor-card admin-editor-details"><summary><span><strong>Matching accessories</strong><small>These real product links power Complete the Look.</small></span><ChevronDown/></summary><input className="admin-match-search" value={search} onChange={event=>setSearch(event.target.value)} placeholder="Search products"/><div className="admin-selected-matches">{form.matchingIds.map(matchId=>{const item=related.find(product=>product.id===matchId);return item?<span key={matchId}>{item.name}<button onClick={()=>update('matchingIds',form.matchingIds.filter(id=>id!==matchId))}><X/></button></span>:null})}</div><div className="admin-match-results">{visibleMatches.map(item=><label key={item.id}><input type="checkbox" checked={form.matchingIds.includes(item.id)} onChange={event=>update('matchingIds',event.target.checked?[...form.matchingIds,item.id]:form.matchingIds.filter(id=>id!==item.id))}/><span><strong>{item.name}</strong><small>{item.status}</small></span></label>)}</div></details>
      <Card title="Search engine listing" description="Edit and preview how this product may appear in search."><div className="admin-search-preview"><span>shopfactory1800.com › products › {form.slug||'product-url'}</span><strong>{form.seoTitle||form.name||'Product title'}</strong><p>{form.seoDescription||form.shortDescription||'Add a concise meta description.'}</p></div><div className="admin-editor-fields two"><Field label="SEO title" help={`${form.seoTitle.length}/60 characters`}><input maxLength={60} value={form.seoTitle} onChange={event=>update('seoTitle',event.target.value)}/></Field><Field label="URL slug"><input value={form.slug} onChange={event=>{p.setSlugTouched(true);update('slug',slugify(event.target.value))}}/></Field><Field label="Meta description" full help={`${form.seoDescription.length}/160 characters`}><textarea rows={4} maxLength={160} value={form.seoDescription} onChange={event=>update('seoDescription',event.target.value)}/></Field></div></Card>
      <details className="admin-editor-card admin-editor-details"><summary><span><strong>Advanced settings</strong><small>Optional internal references.</small></span><ChevronDown/></summary><Field label="External ID"><input value={form.externalId} onChange={event=>update('externalId',event.target.value)}/></Field></details>
      <Card title="Listing disclosures"><div className="admin-editor-fields two">
        <Toggle label="Sponsored listing" checked={form.sponsored} onChange={value=>update('sponsored',value)}/>
        <Field label="Country of origin" help="Use the full country name for imported goods."><input maxLength={100} value={form.countryOfOrigin} onChange={event=>update('countryOfOrigin',event.target.value)}/></Field>
        <Field label="Importer name"><input maxLength={160} value={form.importerName} onChange={event=>update('importerName',event.target.value)}/></Field>
        <Field label="Public importer details" full><textarea maxLength={800} rows={3} value={form.importerDetails} onChange={event=>update('importerDetails',event.target.value)}/></Field>
      </div></Card>
      {p.isNew && p.suggestedSubmission && <Card title="Vendor dataset">
        <p><Link to={`/admin/vendors/products/${p.suggestedSubmission}`}>Open source dataset</Link>. Save the catalogue product to select and link originals.</p>
      </Card>}
      {p.productId && <><CatalogueSourceAndSupplier productId={p.productId} suggestedSubmission={p.suggestedSubmission}/><ProductStudioSettings productId={p.productId}/></>}
    </main><aside className="admin-product-editor__sidebar">
      <Card title="Product status"><label className={`admin-status-select ${form.status}`}><span>Status</span><select value={form.status} onChange={event=>update('status',event.target.value as ProductStatus)}><option value="draft">Draft</option><option value="published">Published</option><option value="archived">Archived</option></select></label><p className="admin-sidebar-help">Only complete, published products appear on the storefront.</p></Card>
      <Card title="Product organisation"><div className="admin-editor-fields">
        <Field label="Category" required error={errors.category}><select data-invalid={Boolean(errors.category)} value={form.categoryId} onChange={event=>{update('categoryId',event.target.value);update('subcategoryId','')}}><option value="">Select category</option>{parents.map(item=><option key={item.id} value={item.id}>{item.name}</option>)}</select></Field>
        {children.length>0&&<Field label="Subcategory"><select value={form.subcategoryId} onChange={event=>update('subcategoryId',event.target.value)}><option value="">Use parent</option>{children.map(item=><option key={item.id} value={item.id}>{item.name}</option>)}</select></Field>}
        <Select label="Fabric" value={form.fabricId} options={options.fabrics} onChange={value=>update('fabricId',value)}/>
        <Select label="Occasion" value={form.occasionId} options={options.occasions} onChange={value=>update('occasionId',value)}/>
        <Field label="Primary colour" help="Type any colour name."><input placeholder="e.g. Forest green" value={form.colourName} onChange={event=>update('colourName',event.target.value)}/></Field>
        <fieldset className="admin-collection-picker"><legend>Collections</legend>{options.collections.map(item=><label key={item.id}><input type="checkbox" checked={form.collectionIds.includes(item.id)} onChange={event=>toggleCollection(item.id,event.target.checked)}/>{item.name}</label>)}</fieldset>
      </div></Card>
      <Card title="Storefront visibility"><div className="admin-visibility-list"><Toggle label="New arrivals" checked={form.isNew} onChange={value=>update('isNew',value)}/><Toggle label="Bestsellers" checked={form.bestseller} onChange={value=>update('bestseller',value)}/><Toggle label="Featured / homepage" checked={form.featured} onChange={value=>update('featured',value)}/>{wedding&&<Toggle label="Wedding collection" checked={form.collectionIds.includes(wedding.id)} onChange={value=>toggleCollection(wedding.id,value)}/>} {festive&&<Toggle label="Festive collection" checked={form.collectionIds.includes(festive.id)} onChange={value=>toggleCollection(festive.id,value)}/>}<div className="admin-visibility-readonly"><span>Complete the Look</span><b>{form.matchingIds.length?`${form.matchingIds.length} linked`:'Not configured'}</b></div></div></Card>
    </aside></div>
    <footer className="admin-product-editor__footer"><span>{p.dirty?'You have unsaved changes.':'All changes saved.'}</span><div><button className="admin-button" onClick={p.onDiscard} disabled={p.saving}>Cancel</button><button className="admin-button primary" disabled={p.saving} onClick={()=>p.onSave(form.status)}>{p.saving?<LoaderCircle className="admin-spin"/>:<Save/>}{p.isNew?'Save product':'Save changes'}</button></div></footer>
    {preview&&<div className="admin-image-preview" role="dialog" aria-modal="true" onClick={()=>setPreview(null)}><button aria-label="Close preview"><X/></button><img src={preview} alt="Full product preview" onClick={event=>event.stopPropagation()}/></div>}
  </div>
}

function Card({title,description,children}:{title:string;description?:string;children:React.ReactNode}){return <section className="admin-editor-card"><header><h2>{title}</h2>{description&&<p>{description}</p>}</header>{children}</section>}
function Field({label,help,error,required,full,children}:{label:string;help?:string;error?:string;required?:boolean;full?:boolean;children:React.ReactNode}){return <label className={`admin-editor-field ${full?'full':''}`}><span>{label}{required&&<b> *</b>}</span>{children}{error?<small className="error"><AlertCircle/>{error}</small>:help?<small>{help}</small>:null}</label>}
function Select({label,value,options,onChange}:{label:string;value:string;options:CatalogueOption[];onChange:(value:string)=>void}){
  const unavailable = value && !options.some(item => item.id === value)
  return <Field label={label}><select value={value} onChange={event=>onChange(event.target.value)}>
    <option value="">Not specified</option>
    {unavailable && <option value={value} disabled>Unavailable {label.toLowerCase()}</option>}
    {options.map(item=><option key={item.id} value={item.id}>{item.name}</option>)}
  </select></Field>
}
function Money({value,onChange,nullable=false}:{value:number|null;onChange:(value:number|null)=>void;nullable?:boolean}){return <div className="admin-currency-input"><span>₹</span><input type="number" min="0" step="0.01" value={value===null?'':value/100} onChange={event=>onChange(nullable&&event.target.value===''?null:Math.max(Math.round(Number(event.target.value)*100),0))}/></div>}
function RichText({value,onChange,invalid}:{value:string;onChange:(value:string)=>void;invalid:boolean}){const ref=useRef<HTMLDivElement>(null);useEffect(()=>{if(ref.current&&ref.current.innerHTML!==value)ref.current.innerHTML=sanitize(value)},[value]);const command=(name:string,arg?:string)=>{document.execCommand(name,false,arg);ref.current?.focus();if(ref.current)onChange(sanitize(ref.current.innerHTML))};return <div className="admin-rich-text" data-invalid={invalid}><div className="admin-rich-text__toolbar"><button onClick={()=>command('bold')}><Bold/></button><button onClick={()=>command('italic')}><Italic/></button><button onClick={()=>command('insertUnorderedList')}><List/></button><button onClick={()=>{const url=window.prompt('Enter a link URL');if(url)command('createLink',url)}}><Link2/></button></div><div ref={ref} className="admin-rich-text__content" contentEditable role="textbox" aria-multiline="true" onInput={event=>onChange(sanitize(event.currentTarget.innerHTML))}/></div>}
function Toggle({label,checked,onChange}:{label:string;checked:boolean;onChange:(value:boolean)=>void}){return <label className="admin-toggle"><span>{label}</span><input type="checkbox" checked={checked} onChange={event=>onChange(event.target.checked)}/><i/></label>}
function variantUpdate(setForm:React.Dispatch<React.SetStateAction<FormState>>,key:string|undefined,values:Partial<EditorVariant>){if(key)setForm(current=>({...current,variants:current.variants.map(variant=>variant.key===key?{...variant,...values}:variant)}))}
function discount(variant?:EditorVariant){if(!variant?.original_price_paise||variant.original_price_paise<=variant.selling_price_paise)return 'No discount';const amount=variant.original_price_paise-variant.selling_price_paise;return `₹${(amount/100).toLocaleString('en-IN')} (${Math.round(amount/variant.original_price_paise*100)}%)`}
function stock(variant?:EditorVariant){if(!variant)return 'Not tracked';const available=variant.quantity_on_hand-variant.reserved;return available<=0?'Out of stock':available<=variant.reorder_level?'Low stock':'In stock'}
function errorMessage(reason:unknown){if(reason instanceof Error)return reason.message;if(reason&&typeof reason==='object'&&'message' in reason&&typeof reason.message==='string')return reason.message;return typeof reason==='string'?reason:'Unable to save this product.'}
function validate(form:FormState,status:ProductStatus,imageCount:number){const errors:Errors={};if(!form.name.trim())errors.name='Enter a product name.';if(!form.slug.trim()||!/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(form.slug))errors.slug='Use lowercase letters, numbers and hyphens.';if(!form.categoryId)errors.category='Choose a category.';const skus=form.variants.map(variant=>variant.sku.trim());if(!skus.length||skus.some(sku=>!sku)||new Set(skus.map(sku=>sku.toUpperCase())).size!==skus.length)errors.sku='Each variant needs a unique SKU.';if(form.variants.some(variant=>variant.selling_price_paise<0||(variant.original_price_paise!==null&&variant.original_price_paise<variant.selling_price_paise)))errors.price='Original price must be at least the selling price.';if(status==='published'){if(!form.variants.some(variant=>variant.is_active)||form.variants.some(variant=>variant.is_active&&variant.selling_price_paise===0))errors.price='Add an active variant with a positive selling price.';if(!form.description.replace(/<[^>]+>/g,'').trim())errors.description='Add a description before publishing.';if(!imageCount)errors.images='Add at least one product image before publishing.'}return errors}
function Skeleton(){return <div className="admin-product-editor"><div className="admin-product-editor__header"><div className="admin-skeleton" style={{width:260,height:40}}/><div className="admin-skeleton" style={{width:280,height:40}}/></div><div className="admin-product-editor__layout"><main>{[1,2,3].map(item=><div className="admin-editor-card" key={item}><div className="admin-skeleton" style={{height:180}}/></div>)}</main><aside><div className="admin-editor-card"><div className="admin-skeleton" style={{height:280}}/></div></aside></div></div>}

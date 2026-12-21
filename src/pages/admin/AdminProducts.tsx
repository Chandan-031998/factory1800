import {useState} from 'react'
import {useMutation,useQuery,useQueryClient} from '@tanstack/react-query'
import {Link,useSearchParams} from 'react-router-dom'
import {Archive,Copy,Download,Edit3,Plus,Search,Upload} from 'lucide-react'
import {adminDataService,type AdminRow} from '../../services/adminData'
import {productService} from '../../services/product'
import {catalogVendors} from '../../services/catalogVendors'
import { CatalogAssignmentDialog } from './vendors/CatalogAssignmentDialog'
import { allPages, downloadAdminCsv, parseCatalogueCsv } from '../../lib/adminTable'
import { newRequestId } from '../../lib/requestId'
import { productAdminService, type ProductInput, type VariantInput } from '../../services/productAdmin'
import { useAdmin } from '../../context/AdminContext'
import { useAuth } from '../../context/AuthContext'
import { hasAdminMfa } from '../../lib/adminMfa'

const money=(paise:unknown)=>new Intl.NumberFormat('en-IN',{style:'currency',currency:'INR',maximumFractionDigits:0}).format(Number(paise??0)/100)

export default function AdminProducts(){
  const [page,setPage]=useState(1),[search,setSearch]=useState(''),[status,setStatus]=useState('all'),[selected,setSelected]=useState<string[]>([]),[confirmArchive,setConfirmArchive]=useState(false),client=useQueryClient()
  const { session }=useAuth()
  const {isAdmin}=useAdmin()
  const canAssign=isAdmin&&hasAdminMfa(session)
  const [params,setParams]=useSearchParams()
  const [assignmentMode,setAssignmentMode]=useState(params.get('assignment') === 'assigned' ? 'assigned' : 'all')
  const [vendor,setVendor]=useState('')
  const [assignmentDialog,setAssignmentDialog]=useState<string[]>([])
  const [notice,setNotice]=useState('')
  const routedProduct=params.get('assign')
  const loadProducts=async(next:number)=>adminDataService.products(next,search,status,(assignmentMode!=='all'||vendor)
    ?await catalogVendors.filter(assignmentMode,vendor||null,search,status,next):undefined)
  const query=useQuery({queryKey:['admin','products',page,search,status,assignmentMode,vendor],queryFn:()=>loadProducts(page)})
  const ids=query.data?.rows.map(row=>row.id)??[]
  const assignments=useQuery({queryKey:['admin','catalog-assignments',ids],queryFn:()=>catalogVendors.state(ids),enabled:canAssign&&ids.length>0,retry:false})
  const vendors=useQuery({queryKey:['admin','catalog-assignment-vendors'],queryFn:catalogVendors.vendors,enabled:canAssign,retry:false})
  const visibleSelected=ids.length>0&&ids.every(id=>selected.includes(id))
  const focusedIds=assignmentDialog.length?assignmentDialog:routedProduct?[routedProduct]:[]
  const closeAssignment=()=>{setAssignmentDialog([]);if(routedProduct)setParams(previous=>{const next=new URLSearchParams(previous);next.delete('assign');return next},{replace:true})}
  const change=useMutation({mutationFn:({ids,next}:{ids:string[];next:'draft'|'published'|'archived'})=>adminDataService.setProducts(ids,next),onSuccess:()=>{setSelected([]);setConfirmArchive(false);void client.invalidateQueries({queryKey:['admin','products']});void client.invalidateQueries({queryKey:['products']})}})
  const copy=useMutation({mutationFn:adminDataService.duplicateProduct,onSuccess:()=>{
    setNotice('Draft copy created with zero stock.')
    void client.invalidateQueries({queryKey:['admin','products']})
  }})
  const importList=useMutation({mutationFn:importCatalogueCsv,onSuccess:count=>setNotice(`${count} products imported as drafts.`),
    onSettled:()=>client.invalidateQueries({queryKey:['admin','products']})})
  const exportList=useMutation({mutationFn:()=>allPages(loadProducts),onSuccess:rows=>{
    const columns=['id','external_id','name','slug','sku','category_name','selling_price_paise','available_stock','status','updated_at']
    downloadAdminCsv('products.csv',columns,rows.map(row=>columns.map(key=>row[key])))
  }})
  const rows=(query.data?.rows??[]) as Array<AdminRow&{original_price_paise:number|null}>
  return <><header className="admin-page-header"><div><h1>Products</h1><p>Manage the live catalogue, variants, pricing, stock and publication state.</p></div><div className="admin-actions"><button className="admin-button" disabled={exportList.isPending} onClick={()=>exportList.mutate()}><Download/>Export CSV</button><label className="admin-button"><Upload/>Import CSV<input hidden type="file" accept=".csv" disabled={importList.isPending} onChange={event=>{const file=event.target.files?.[0];if(file)importList.mutate(file);event.target.value=''}}/></label><Link className="admin-button primary" to="/admin/products/new"><Plus/>Add product</Link></div></header>
  {notice&&<p className="admin-product-message success" role="status">{notice}</p>}
  {query.error&&<p className="admin-error" role="alert">{query.error.message}</p>}
  {assignments.error&&<p className="admin-error" role="alert">{assignments.error.message}</p>}
  {(change.error??copy.error??importList.error??exportList.error)&&<p role="alert" className="admin-error">{(change.error??copy.error??importList.error??exportList.error)?.message}</p>}
  <div className="admin-toolbar"><div className="admin-search" style={{width:320}}><Search/><input value={search} onChange={event=>{setSearch(event.target.value);setPage(1)}} placeholder="Search name, ID or slug"/></div><select value={status} onChange={event=>{setStatus(event.target.value);setPage(1)}}><option value="all">All statuses</option><option value="published">Published</option><option value="draft">Draft</option><option value="archived">Archived</option></select>{canAssign&&<>
    <select aria-label="Assignment status" value={assignmentMode} onChange={event=>{setAssignmentMode(event.target.value);setPage(1)}}>
      <option value="all">All assignments</option><option value="assigned">Assigned</option><option value="unassigned">Unassigned</option>
    </select>
    <select aria-label="Assigned vendor" value={vendor} onChange={event=>{setVendor(event.target.value);setPage(1)}}>
      <option value="">All vendors</option>{vendors.data?.map(item=><option value={item.id} key={item.id}>{item.store_name}</option>)}
    </select>
    {selected.length>0&&<button className="admin-button primary" disabled={selected.length>100} onClick={()=>setAssignmentDialog(selected)}>Assign vendor ({selected.length})</button>}
  </>}{selected.length>0&&<><button className="admin-button" onClick={()=>change.mutate({ids:selected,next:'published'})}>Publish {selected.length}</button><button className="admin-button" onClick={()=>change.mutate({ids:selected,next:'draft'})}>Unpublish</button><button className="admin-button danger" onClick={()=>setConfirmArchive(true)}><Archive/>Archive</button></>}</div>
  <div className="admin-table-wrap"><table className="admin-table"><thead><tr><th><input type="checkbox" aria-label="Select all products on this page" checked={visibleSelected} onChange={event=>setSelected(current=>event.target.checked?[...new Set([...current,...ids])]:current.filter(id=>!ids.includes(id)))}/></th><th>Product</th><th>SKU</th><th>Category</th><th>Price</th><th>Stock</th><th>Assigned vendor</th><th>Status</th><th>Updated</th><th>Actions</th></tr></thead><tbody>{query.isLoading?Array.from({length:8},(_,index)=><tr key={index}>{Array.from({length:10},(_,cell)=><td key={cell}><div className="admin-skeleton"/></td>)}</tr>):rows.map(row=>{const active=assignments.data?.find(item=>item.product_id===row.id&&!item.ended_at);return <tr key={row.id}><td><input type="checkbox" aria-label={`Select ${String(row.name)}`} checked={selected.includes(row.id)} onChange={event=>setSelected(current=>event.target.checked?[...current,row.id]:current.filter(id=>id!==row.id))}/></td><td><div className="admin-product-cell"><img src={productService.publicImageUrl(String(row.image_path??''))} alt=""/><span><strong>{String(row.name)}</strong><small>{String(row.slug)}</small></span></div></td><td>{String(row.sku)}</td><td>{String(row.category_name)}</td><td><strong>{money(row.selling_price_paise)}</strong>{row.original_price_paise&&<small><s>{money(row.original_price_paise)}</s></small>}</td><td><span className={`admin-status ${Number(row.available_stock)>0?'published':'pending'}`}>{Number(row.available_stock)}</span></td><td>{canAssign?(active?.vendor_name??(assignments.isFetching?'Loading…':assignments.isError?'Unavailable':'Unassigned')):'—'}</td><td><span className={`admin-status ${row.status}`}>{String(row.status)}</span></td><td>{new Date(String(row.updated_at)).toLocaleDateString('en-IN')}</td><td><div className="admin-table-actions"><Link className="admin-icon-button" to={`/admin/products/${row.id}/edit`} aria-label={`Edit ${row.name}`}><Edit3/></Link><button className="admin-icon-button" disabled={copy.isPending} onClick={()=>copy.mutate(row.id)} aria-label={`Duplicate ${row.name}`}><Copy/></button>{canAssign&&<button className="admin-button" onClick={()=>setAssignmentDialog([row.id])}>{active?'Manage assignment':'Assign vendor'}</button>}</div></td></tr>})}</tbody></table>{!query.isLoading&&!rows.length&&<div className="admin-empty"><div><Archive/><h3>No products match</h3><p>Adjust the filters or create a new product.</p></div></div>}</div>
  <div className="admin-pagination"><span>{query.data?.count??0} products</span><div className="admin-actions"><button className="admin-button" disabled={page===1} onClick={()=>setPage(value=>value-1)}>Previous</button><span>Page {page}</span><button className="admin-button" disabled={page*20>=(query.data?.count??0)} onClick={()=>setPage(value=>value+1)}>Next</button></div></div>
  {canAssign&&focusedIds.length>0&&<CatalogAssignmentDialog ids={focusedIds} close={closeAssignment} saved={message=>{closeAssignment();setNotice(message);setSelected([])}}/>}
  {confirmArchive&&<div className="admin-dialog-backdrop" role="presentation"><div className="admin-dialog" role="alertdialog" aria-modal="true" aria-labelledby="archive-title"><h2 id="archive-title">Archive {selected.length} product{selected.length===1?'':'s'}?</h2><p>Archived products disappear from the public catalogue. Historical order records remain intact.</p><div className="admin-actions"><button className="admin-button" onClick={()=>setConfirmArchive(false)}>Cancel</button><button className="admin-button danger" disabled={change.isPending} onClick={()=>change.mutate({ids:selected,next:'archived'})}>{change.isPending?'Archiving…':'Archive products'}</button></div></div></div>}
  </>
}

async function importCatalogueCsv(file:File) {
  if(file.size>2_000_000)throw new Error('Use a CSV file under 2 MB.')
  const categories=await adminDataService.categories()
  const entries=parseCatalogueCsv(await file.text()).map((row,index)=>{
    const category=categories.find(item=>item.slug===row.category_slug)
    const slug=row.slug||row.name.toLowerCase().replace(/[^a-z0-9]+/g,'-').replace(/^-|-$/g,'')
    const price=Number(row.price??'')
    if(!category||!row.name||!slug||row.sku&&(!row.price||!Number.isFinite(price)||price<=0))
      throw new Error(`CSV row ${index+2} needs a valid category, name and price for its SKU.`)
    const product:ProductInput={category_id:category.id,name:row.name,slug,description:row.description||'',
      external_id:row.external_id||null,status:'draft',care_instructions:null,fabric_id:null,occasion_id:null,
      primary_colour_id:null,seo_title:null,seo_description:null,is_featured:false,is_new:false,is_bestseller:false,metadata:{}}
    const variants:Array<VariantInput&{expected_quantity:null}>=row.sku?[{
      sku:row.sku,title:row.variant||'Default',colour_id:null,size_id:null,
      selling_price_paise:Math.round(price*100),original_price_paise:null,weight_grams:null,attributes:{},
      is_active:true,quantity_on_hand:0,reorder_level:3,expected_quantity:null,
    }]:[]
    return {product,variants}
  })
  for(const [index,{product,variants}] of entries.entries()){
    try{await productAdminService.saveEditor(newRequestId(),product,null,variants,[],[],[],[])}
    catch(error){throw new Error(`CSV row ${index+2} failed after ${index} drafts were saved. ${error instanceof Error?error.message:''}`,{cause:error})}
  }
  return entries.length
}

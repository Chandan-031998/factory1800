import {useState} from 'react'
import {useLocation,useSearchParams} from 'react-router-dom'
import {useMutation,useQuery,useQueryClient} from '@tanstack/react-query'
import {Download,Plus,Search} from 'lucide-react'
import {adminDataService,resourceSearch,type AdminRow} from '../../services/adminData'

import { BannerImage, BannerRecordDialog, type BannerAction } from './BannerRecordDialog'
import { CashfreePayments } from './CashfreePayments'
import { AdminPagination } from '../../components/admin/AdminPagination'
import { allPages, downloadAdminCsv } from '../../lib/adminTable'
import { ContentRecordEditor } from './ContentRecordEditor'
import { canEditResource } from './editableContent'
import { CatalogueGroupItems } from './CatalogueGroupItems'
import { useAdmin } from '../../context/AdminContext'
import { LogisticsDeliveryReview } from './LogisticsDeliveryReview'
import { CatalogReturnDetail } from './vendors/CatalogReturnDetail'

type Resource=Parameters<typeof adminDataService.resource>[0]
const workspaces:Record<string,{title:string;copy:string;resources:Array<[string,Resource]>}>={
  'complete-look':{title:'Complete the Look',copy:'Curated outfits, matching products, variants and optional bundle pricing.',resources:[['Curated outfits','product_bundles']]},
  coupons:{title:'Coupons & offers',copy:'Discount eligibility, dates and usage limits are validated by trusted order logic.',resources:[['Coupons','coupons'],['Promotions','promotions']]},
  banners:{title:'Banners & homepage',copy:'Manage live banners and homepage section ordering without a source-code change.',resources:[['Banners','banners'],['Homepage sections','homepage_sections']]},
  content:{title:'Website content',copy:'Published navigation, pages and FAQs update the storefront without a deployment.',resources:[['Navigation','navigation_menus'],['Pages','content_pages'],['FAQs','faqs']]},
  reviews:{title:'Reviews',copy:'Moderate customer product reviews before publication.',resources:[['Product reviews','product_reviews']]},
  payments:{title:'Customer payments',copy:'Review recorded customer payment transactions.',resources:[['Payments','payments']]},
  returns:{title:'Returns & Reverse Pickup',copy:'Review customer return requests and recorded refund workflows.',resources:[['Returns','return_requests'],['Refunds','refunds']]},
  newsletters:{title:'Newsletter subscribers',copy:'View and export newsletter consent records stored in Supabase.',resources:[['Subscribers','newsletter_subscribers']]},
  enquiries:{title:'Customer enquiries',copy:'Manage contact enquiries and customer support tickets.',resources:[['Contact enquiries','contact_messages'],['Support tickets','support_tickets']]},
  'audit-logs':{title:'Audit logs',copy:'Immutable history of sensitive administrative operations.',resources:[['Audit events','audit_logs']]},
}
const publicKeys:Partial<Record<Resource,string[]>>={
  banners:['banners'],homepage_sections:['homepage-sections'],navigation_menus:['navigation'],
  content_pages:['content-page'],faqs:['faqs'],coupons:['checkout-quote','cart-quote'],
  product_bundles:['products'],
}

export default function AdminWorkspace() {
  const [params,setParams]=useSearchParams()
  const {can}=useAdmin()
  const key=useLocation().pathname.split('/').at(-1)??'content'
  const workspace=workspaces[key]??workspaces.content
  const [resource,setResource]=useState<Resource>(workspace.resources[0][1])
  const [search,setSearch]=useState('')
  const [page,setPage]=useState(1)
  const [editing,setEditing]=useState<AdminRow|'new'|null>(null)
  const [bundle,setBundle]=useState<string|null>(null)
  const [bannerAction,setBannerAction]=useState<BannerAction|null>(null)
  const client=useQueryClient()
  const query=useQuery({queryKey:['admin','resource',resource,page,search],queryFn:()=>adminDataService.resourcePage(resource,page,search)})
  const refreshResource=async(table:Resource)=>{
    await Promise.all([client.invalidateQueries({queryKey:['admin','resource',table]}),
      ...(publicKeys[table]??[]).map(name=>client.invalidateQueries({queryKey:[name]}))])
  }
  const update=useMutation({mutationFn:({id,values}:{id:string;values:Record<string,unknown>})=>
    adminDataService.updateResource(resource as Parameters<typeof adminDataService.updateResource>[0],id,values),
    onSuccess:()=>refreshResource(resource)})
  const exportList=useMutation({mutationFn:()=>allPages(next=>adminDataService.resourcePage(resource,next,search)),onSuccess:rows=>{
    const fields=columnKeys(resource,rows[0])
    downloadAdminCsv(`${resource}.csv`,fields,rows.map(row=>fields.map(field=>row[field])))
  }})
  const returnId=key==='returns'&&resource==='return_requests'?params.get('selected'):null
  const validReturnId=typeof returnId==='string'&&/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(returnId)
  const focusedReturn=useQuery({queryKey:['admin','return-request',returnId],
    queryFn:()=>adminDataService.returnRequest(returnId!),enabled:validReturnId,retry:false})
  const rows=query.data?.rows??[]
  const fields=columnKeys(resource,rows[0])
  const failure=query.error??update.error??exportList.error
  return <>
    <header className="admin-page-header"><div><h1>{workspace.title}</h1><p>{workspace.copy}</p></div>
      <div className="admin-actions">
        <button className="admin-button" disabled={exportList.isPending} onClick={()=>exportList.mutate()}><Download/>Export</button>
        {resource==='banners'&&<button className="admin-button primary" onClick={()=>setBannerAction({type:'create'})}><Plus/>Create</button>}
        {canEditResource(resource)&&<button className="admin-button primary" onClick={()=>setEditing('new')}><Plus/>Create</button>}
      </div>
    </header>
    {key==='payments'&&<CashfreePayments/>}
    {resource==='return_requests'&&can('orders.manage')&&<LogisticsDeliveryReview kind="reverse"/>}
    <div className="admin-toolbar">
      {workspace.resources.map(([label,value])=><button className={`admin-button ${resource===value?'primary':''}`} key={value}
        onClick={()=>{setResource(value);setPage(1);setSearch('');setEditing(null);setBundle(null)}}>{label}</button>)}
      {resourceSearch[resource]&&<div className="admin-search"><Search/>
        <input aria-label="Search records" value={search} onChange={event=>{setSearch(event.target.value);setPage(1)}} placeholder="Search records"/>
      </div>}
    </div>
    {editing&&<ContentRecordEditor key={editing==='new'?'new':editing.id} resource={resource as Parameters<typeof adminDataService.createResource>[0]}
      row={editing==='new'?undefined:editing} done={()=>{setEditing(null);void refreshResource(resource)}}/>}
    {bundle&&<CatalogueGroupItems kind="bundle" id={bundle} close={()=>setBundle(null)}/>}
    {failure&&<p role="alert" className="admin-error">{failure.message}</p>}
    {bannerAction&&<BannerRecordDialog action={bannerAction} close={()=>setBannerAction(null)} saved={async()=>{
      await refreshResource('banners');setBannerAction(null)
    }}/>}
    <div className="admin-table-wrap"><table className="admin-table">
      <thead><tr>{resource==='banners'&&<th>Image</th>}{fields.map(field=><th key={field}>{field.replaceAll('_',' ')}</th>)}<th>Actions</th></tr></thead>
      <tbody>{rows.map(row=><tr key={row.id}>
        {resource==='banners'&&<td><BannerImage path={String(row.image_path??'')} alt={String(row.name??'Banner')}/></td>}
        {fields.map(field=><td key={field}>{renderValue(field,row[field])}</td>)}
        <td><div className="admin-table-actions">
          {canEditResource(resource,row)&&!(resource==='product_bundles'&&row.status==='published')&&
            <button className="admin-button" onClick={()=>setEditing(row)}>Edit</button>}
          {resource==='product_reviews'&&<>
            <button className="admin-button" onClick={()=>update.mutate({id:row.id,values:{status:'published',published_at:new Date().toISOString()}})}>Approve</button>
            <button className="admin-button danger" onClick={()=>update.mutate({id:row.id,values:{status:'rejected'}})}>Reject</button>
          </>}
          {resource==='support_tickets'&&<select aria-label="Ticket status" value={String(row.status)}
            onChange={event=>update.mutate({id:row.id,values:{status:event.target.value}})}>
            <option value="open">Open</option><option value="in_progress">In progress</option><option value="resolved">Resolved</option><option value="closed">Closed</option>
          </select>}
          {resource==='return_requests'&&<button className="admin-button" onClick={()=>setParams({selected:row.id})}>Review return</button>}
          {resource==='banners'&&<>
            <button className="admin-button" onClick={()=>setBannerAction({type:'edit',banner:row})}>Edit</button>
            <button className="admin-button danger" onClick={()=>setBannerAction({type:'delete',banner:row})}>Delete</button>
          </>}
          {(['banners','homepage_sections','navigation_menus','faqs'].includes(resource)||
            (resource==='content_pages'&&canEditResource(resource,row)))&&
            <button className="admin-button" onClick={()=>update.mutate({id:row.id,values:{is_published:!row.is_published}})}>
              {row.is_published?'Hide':'Publish'}
            </button>}
          {['coupons','promotions'].includes(resource)&&<button className="admin-button"
            onClick={()=>update.mutate({id:row.id,values:{is_active:!row.is_active}})}>{row.is_active?'Deactivate':'Activate'}</button>}
          {resource==='product_bundles'&&(row.status==='draft'?<button className="admin-button" onClick={()=>setBundle(row.id)}>Edit components</button>:
            row.status==='published'?<button className="admin-button" onClick={()=>update.mutate({id:row.id,values:{status:'draft'}})}>Disable</button>:null)}
        </div></td>
      </tr>)}</tbody>
    </table></div>
    {query.isPending?<p role="status">Loading records…</p>:!rows.length&&!failure?<p>No records match.</p>:null}
    <AdminPagination page={page} count={query.data?.count??0} change={setPage}/>
    {returnId&&validReturnId&&focusedReturn.isPending&&<p role="status">Loading return request…</p>}
    {returnId&&(!validReturnId||focusedReturn.isError||(focusedReturn.isSuccess&&!focusedReturn.data))&&
      <p role="alert">This return request is unavailable. <button className="admin-button" onClick={()=>setParams({})}>Dismiss</button></p>}
    {focusedReturn.data&&<CatalogReturnDetail key={focusedReturn.data.id} entry={focusedReturn.data} close={()=>setParams({})}
      refresh={()=>{void query.refetch();void focusedReturn.refetch()}}/>}
  </>
}
function columnKeys(resource:Resource,row?:AdminRow){const preferred:Record<string,string[]>={product_bundles:['name','status','fixed_price_paise','starts_at','ends_at'],coupons:['code','discount_type','discount_value','is_active','starts_at','ends_at'],promotions:['name','is_active','starts_at','ends_at'],banners:['name','placement','heading','is_published','starts_at'],homepage_sections:['section_key','section_type','heading','is_published','sort_order'],navigation_menus:['menu_key','label','url','is_published','sort_order'],content_pages:['slug','title','is_published','published_at'],faqs:['question','category','is_published','sort_order'],product_reviews:['rating','title','body','status','created_at'],newsletter_subscribers:['email','status','consent_source','created_at'],contact_messages:['name','email','subject','status','created_at'],support_tickets:['subject','status','priority','created_at'],return_requests:['reason','status','created_at'],refunds:['amount_paise','status','reason','created_at'],payments:['provider','provider_payment_id','amount_paise','status','created_at'],audit_logs:['action','table_name','actor_id','record_id','created_at']};return preferred[resource]??Object.keys(row??{}).slice(0,6)}
function renderValue(key:string,value:unknown){if(key.includes('paise'))return `₹${(Number(value??0)/100).toLocaleString('en-IN')}`;if(key==='is_published'||key==='is_active')return <span className={`admin-status ${value?'published':'archived'}`}>{value?'Active':'Inactive'}</span>;if(key==='status')return <span className={`admin-status ${value}`}>{String(value).replaceAll('_',' ')}</span>;if(key.includes('_at')&&value)return new Date(String(value)).toLocaleDateString('en-IN');return typeof value==='object'?JSON.stringify(value):String(value??'—')}

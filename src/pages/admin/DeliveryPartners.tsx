import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useAdmin } from '../../context/AdminContext'
import { useAuth } from '../../context/AuthContext'
import { hasAdminMfa } from '../../lib/adminMfa'
import { formatPrice } from '../../lib/format'
import { localDelivery, type DeliveryPartner } from '../../services/localDelivery'
import type { Json } from '../../types/database.types'
import { AdminPagination } from '../../components/admin/AdminPagination'

const key=['admin','delivery-partners']
export function DeliveryPartners(){
  const {can,isAdmin}=useAdmin()
  const {session}=useAuth()
  const enabled=hasAdminMfa(session)&&(isAdmin||can('settings.manage'))
  const [search,setSearch]=useState('')
  const [status,setStatus]=useState('all')
  const [page,setPage]=useState(1)
  const [selected,setSelected]=useState<DeliveryPartner|'new'|null>(null)
  const client=useQueryClient()
  const query=useQuery({queryKey:[...key,search,status,page],queryFn:()=>localDelivery.list(search,status,page),enabled,retry:false})
  const holds=useQuery({queryKey:['admin','historical-delivery-holds'],queryFn:localDelivery.holds,enabled:enabled&&isAdmin,retry:false})
  const save=useMutation({mutationFn:(change:Json)=>localDelivery.save(change),onSuccess:partner=>{
    setSelected(partner)
    void client.invalidateQueries({queryKey:key})
    void client.invalidateQueries({queryKey:['admin','delivery-partner-options']})
  }})
  if(!enabled)return null
  return <section className="admin-panel" id="delivery-partners">
    <header><h2>Delivery partners</h2></header>
    {!!((holds.data?.forward??0)+(holds.data?.reverse??0))&&<p role="status">
      {holds.data?.forward} historical forward and {holds.data?.reverse} reverse bookings require review before replacement.
    </p>}
    <div className="admin-toolbar">
      <label className="admin-field">Search delivery partners<input value={search} maxLength={120}
        onChange={event=>{setSearch(event.target.value);setPage(1)}} placeholder="Name, city, state or PIN"/></label>
      <label className="admin-field">Partner status<select value={status} onChange={event=>{setStatus(event.target.value);setPage(1)}}>
        <option value="all">All</option><option value="active">Active</option><option value="inactive">Inactive</option>
      </select></label>
      <button type="button" className="admin-button primary" onClick={()=>{setSelected('new');save.reset()}}>Add delivery partner</button>
    </div>
    {(query.error??save.error)&&<p role="alert" className="admin-error">{(query.error??save.error)?.message}</p>}
    {query.isPending&&<p role="status">Loading delivery partners…</p>}
    {save.isSuccess&&<p role="status">Delivery partner saved.</p>}
    {query.data&&<>
      {query.data.rows.length===0?<p>No delivery partners found.</p>:<div className="admin-table-wrap">
        <table className="admin-table"><thead><tr><th>Name</th><th>Service area</th><th>Partner charge</th><th>Status</th></tr></thead>
          <tbody>{query.data.rows.map(partner=><tr key={partner.id}>
            <td><button type="button" className="admin-button" onClick={()=>{setSelected(partner);save.reset()}}>{partner.name}</button></td>
            <td>{partner.city}, {partner.state} · {partner.pins.length} PINs</td><td>{formatPrice(partner.charge_paise/100)}</td>
            <td>{partner.active?'Active':'Inactive'}</td>
          </tr>)}</tbody>
        </table>
      </div>}
      <AdminPagination page={page} count={query.data.count} change={setPage} size={25}/>
    </>}
    {selected&&<PartnerEditor key={selected==='new'?'new':selected.id+selected.updated_at}
      partner={selected==='new'?null:selected} busy={save.isPending} submit={values=>save.mutate(values)}
      close={()=>setSelected(null)}/>}
  </section>
}
function PartnerEditor({partner,busy,submit,close}:{partner:DeliveryPartner|null;busy:boolean;submit:(change:Json)=>void;close:()=>void}){
  return <form className="admin-form admin-assignment-card" onSubmit={event=>{
    event.preventDefault()
    const fields=new FormData(event.currentTarget)
    const field=(name:string)=>String(fields.get(name)??'').trim()
    submit({id:partner?.id??null,updated_at:partner?.updated_at??null,name:field('name'),contact_person:field('contact_person'),
      phone:field('phone'),email:field('email'),office_address:field('office_address'),city:field('city'),state:field('state'),
      pins:field('pins').split(/[\s,]+/).filter(Boolean),delivery_type:field('delivery_type'),
      charge_paise:Number(field('charge_paise')),days_min:Number(field('days_min')),days_max:Number(field('days_max')),
      tracking_website:field('tracking_website'),active:fields.has('active'),remarks:field('remarks')})
  }}>
    <h3 className="full">{partner?'Delivery partner details':'New delivery partner'}</h3>
    {partner&&<p className="full">ID {partner.id} · Created {new Date(partner.created_at).toLocaleDateString('en-IN')}
      {' · '}Updated {new Date(partner.updated_at).toLocaleString('en-IN')}</p>}
    {([
      ['name','Partner name','text',120,true],['contact_person','Contact person','text',120,true],
      ['phone','Phone','tel',24,true],['email','Email','email',254,false],
      ['city','City','text',100,true],['state','State','text',100,true],['tracking_website','Tracking website','url',500,false],
    ] as const).map(([name,label,type,max,required])=><label className="admin-field" key={name}>{label}
      <input name={name} type={type} required={required} maxLength={max} defaultValue={partner?.[name]??''}/></label>)}
    <label className="admin-field full">Office address<textarea name="office_address" required maxLength={450} defaultValue={partner?.office_address}/></label>
    <label className="admin-field full">Serviceable PINs<textarea name="pins" required defaultValue={partner?.pins.join(', ')}
      placeholder="Separate PIN codes with commas or new lines"/></label>
    <label className="admin-field">Delivery type<select name="delivery_type" defaultValue={partner?.delivery_type??'local_courier'}>
      <option value="local_courier">Local courier</option><option value="local_fleet">Local fleet</option><option value="store_delivery">Store delivery</option>
    </select></label>
    <label className="admin-field">Partner charge (paise)<input name="charge_paise" type="number" min="0" required defaultValue={partner?.charge_paise??0}/></label>
    <label className="admin-field">Minimum delivery days<input name="days_min" type="number" min="0" max="60" required defaultValue={partner?.days_min??1}/></label>
    <label className="admin-field">Maximum delivery days<input name="days_max" type="number" min="0" max="60" required defaultValue={partner?.days_max??3}/></label>
    <label className="admin-field full">Internal remarks<textarea name="remarks" maxLength={2000} defaultValue={partner?.remarks}/></label>
    <label className="admin-check full"><input name="active" type="checkbox" defaultChecked={partner?.active??true}/>Active for new shipments</label>
    <div className="admin-actions full">
      <button className="admin-button primary" disabled={busy}>Save delivery partner</button>
      {partner?.active&&<button className="admin-button" type="button" disabled={busy} onClick={()=>{
        if(window.confirm('Deactivate this partner for new orders and shipment assignments?'))
          submit({id:partner.id,updated_at:partner.updated_at,action:'deactivate'})
      }}>Deactivate partner</button>}
      <button className="admin-button" type="button" onClick={close}>Close partner details</button>
    </div>
  </form>
}

import { useState, type FormEvent, type ReactNode } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useSearchParams } from 'react-router-dom'
import { AdminPagination } from '../../components/admin/AdminPagination'
import { useAdmin } from '../../context/AdminContext'
import { useAuth } from '../../context/AuthContext'
import { hasAdminMfa } from '../../lib/adminMfa'
import { requireSupabase } from '../../lib/supabase'
import type { Json } from '../../types/database.types'
import { LogisticsPortalAccess } from './LogisticsPortalAccess'
import { LogisticsPortalReview } from './LogisticsPortalReview'

type City = { id: string; name: string; state: string }
type Zone = { id: string; name: string; city_id: string; pins: string[] }
type Hub = { id: string; name: string; zone_id: string; address: string; opens_at: string; closes_at: string }
type Rider = {
  id: string; rider_code: string; name: string; phone: string; email: string; office_address: string
  city: string; state: string; zone_id: string | null; hub_id: string | null
  joined_on: string; available: boolean; status: string; verification_status: string
  vehicle_type: string; vehicle_registration: string; bank_last4: string | null; updated_at: string; partner_version: string
}
type Directory = { riders: Rider[]; count: number; cities: City[]; zones: Zone[]; hubs: Hub[] }
const queryKey = ['admin', 'managed-riders']
const vehicles = [
  ['bicycle','Bicycle'], ['two_wheeler','Two-wheeler'], ['three_wheeler','Three-wheeler'], ['car','Car'], ['van','Van'],
] as const

async function manage<T>(action: string, details: Json) {
  const { data, error } = await requireSupabase().rpc('core_hd1_admin', { action, details })
  if (error?.code === 'PGRST202') throw new Error('Rider Management requires database migration 109.')
  if (error) throw new Error(error.message)
  return data as T
}

function submitForm(event: FormEvent<HTMLFormElement>, save: (fields: Record<string,string>) => void) {
  event.preventDefault()
  const fields = Object.fromEntries([...new FormData(event.currentTarget)].map(([key,value]) => [key,String(value).trim()]))
  save(fields)
}

function Field({ label, children }: { label: string; children: ReactNode }) {
  return <label className="admin-field">{label}{children}</label>
}

export function RiderManagement() {
  const { isAdmin } = useAdmin()
  const { session } = useAuth()
  const authorized = isAdmin && hasAdminMfa(session)
  const [params,setParams] = useSearchParams()
  const requested = params.get('partner') ?? ''
  const target = /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(requested) ? requested : ''
  const [search,setSearch] = useState('')
  const [page,setPage] = useState(1)
  const [selected,setSelected] = useState('')
  const client = useQueryClient()
  const directory = useQuery({
    queryKey:[...queryKey,search,page,target], queryFn:() => manage<Directory>('read',{search,page,id:target}), enabled:authorized, retry:false,
  })
  const update = useMutation({
    mutationFn:({action,details}:{action:string;details:Json}) => manage<{id:string}>(action,details),
    onSuccess:() => Promise.all([
      client.invalidateQueries({queryKey}),
      client.invalidateQueries({queryKey:['admin','delivery-partners']}),
      client.invalidateQueries({queryKey:['admin','delivery-partner-options']}),
      client.invalidateQueries({queryKey:['admin','logistics-portal-rollout']}),
    ]),
  })
  const invite = useMutation({mutationFn:(email:string) => manage<{id:string}>('invite',{email})})
  const portalUrl = (import.meta.env.VITE_LOGISTICS_PORTAL_URL?.trim() || 'https://logistics.shopfactory1800.com').replace(/\/$/,'')
  const data = directory.data
  const rider = data?.riders.find(item => item.id === (selected || target))
  const save = (action:string,details:Json) => update.mutate({action,details})

  if (!authorized) return <p>Administrator access and authenticator verification are required.</p>
  return <>
    <section className="admin-panel">
      <h2>Rider directory</h2>
      <div className="admin-toolbar"><Field label="Search by name or Rider ID">
        <input value={search} maxLength={120} onChange={event=>{setParams({});setSearch(event.target.value);setPage(1);setSelected('')}}/>
      </Field>{target && <button type="button" className="admin-button" onClick={()=>{setSelected('');setParams({})}}>Show all riders</button>}</div>
      {directory.isPending && <p role="status">Loading rider directory…</p>}
      {directory.error && <p role="alert" className="admin-error">{directory.error.message}</p>}
      {data && <>
        {data.riders.length ? <div className="admin-table-wrap"><table className="admin-table">
          <thead><tr><th>Rider ID</th><th>Name</th><th>City and zone</th><th>Status</th><th>Availability</th></tr></thead>
          <tbody>{data.riders.map(row=><tr key={row.id}>
            <td>{row.rider_code}</td><td><button type="button" className="admin-button" onClick={()=>{setSelected(row.id);update.reset()}}>{row.name}</button></td>
            <td>{row.zone_id ? `${row.city} · ${data.zones.find(zone=>zone.id===row.zone_id)?.name ?? ''}` : 'Unassigned'}</td>
            <td>{row.status}</td><td>{row.available && row.status==='active' ? 'Available' : 'Unavailable'}</td>
          </tr>)}</tbody>
        </table></div> : <p>No matching approved riders.</p>}
        <AdminPagination page={page} count={data.count} size={25} change={next=>{setPage(next);setSelected('')}}/>
      </>}
      {update.error && <p role="alert" className="admin-error">{update.error.message}</p>}
      {update.isSuccess && <p role="status">Changes saved.</p>}
      {rider && data && <RiderEditor key={rider.id+rider.updated_at+rider.partner_version} rider={rider} data={data}
        disabled={update.isPending} save={fields=>save('rider',fields)} />}
      {rider && <LogisticsPortalAccess key={rider.id} partner={rider} showPilotControl={false}/>}
    </section>
    {data && <NetworkEditor data={data} disabled={update.isPending} save={save}/>}
    <section className="admin-panel">
      <h2>Rider onboarding</h2>
      <form className="admin-form" onSubmit={event=>submitForm(event,fields=>invite.mutate(fields.email))}>
        <Field label="Invitation email"><input type="email" name="email" maxLength={254} required/></Field>
        <div className="admin-actions full"><button className="admin-button" disabled={invite.isPending}>Create rider invitation link</button></div>
      </form>
      {invite.error && <p role="alert" className="admin-error">{invite.error.message}</p>}
      {invite.data && <Field label="Private rider invitation link">
        <input value={`${portalUrl}/register?invite=${invite.data.id}`} readOnly onFocus={event=>event.target.select()}/>
      </Field>}
      <LogisticsPortalReview ridersOnly/>
    </section>
  </>
}

function RiderEditor({rider,data,disabled,save}:{rider:Rider;data:Directory;disabled:boolean;save:(fields:Json)=>void}) {
  const [city,setCity] = useState(data.zones.find(item=>item.id===rider.zone_id)?.city_id ?? '')
  const [zone,setZone] = useState(rider.zone_id ?? '')
  const [hub,setHub] = useState(rider.hub_id ?? '')
  const [vehicle,setVehicle] = useState(rider.vehicle_type)
  const [status,setStatus] = useState(rider.status)
  const zones = data.zones.filter(item=>item.city_id===city)
  const hubs = data.hubs.filter(item=>item.zone_id===zone)

  return <form className="admin-form admin-assignment-card" onSubmit={event=>submitForm(event,fields=>save({
    ...fields,id:rider.id,version:rider.updated_at,partner_version:rider.partner_version,parent:zone,hub_id:hub,
    available:fields.available==='on',clear_bank:fields.clear_bank==='on',
  }))}>
    <h3 className="full">{rider.rider_code} · {rider.name}</h3>
    <p className="full">Joined {rider.joined_on} · Verification {rider.verification_status.replaceAll('_',' ')}</p>
    <Field label="Full name"><input name="name" maxLength={120} defaultValue={rider.name} required/></Field>
    <Field label="Phone"><input name="phone" type="tel" maxLength={24} defaultValue={rider.phone} required/></Field>
    <Field label="Verified sign-in email"><input value={rider.email} readOnly/></Field>
    <Field label="Rider status"><select name="status" value={status} onChange={event=>setStatus(event.target.value)}>
      <option value="inactive">Inactive</option><option value="active">Active</option><option value="suspended">Suspended</option>
    </select></Field>
    <label className="admin-field full">Residential address<textarea name="address" minLength={4} maxLength={450} defaultValue={rider.office_address} required/></label>
    <Field label="Vehicle type"><select name="vehicle_type" value={vehicle} onChange={event=>setVehicle(event.target.value)}>
      {vehicles.map(([code,label])=><option key={code} value={code}>{label}</option>)}
    </select></Field>
    {vehicle!=='bicycle' && <Field label="Vehicle registration"><input name="vehicle_registration" maxLength={20} defaultValue={rider.vehicle_registration} required/></Field>}
    <Field label="Assigned city"><select value={city} onChange={event=>{setCity(event.target.value);setZone('');setHub('')}} required={status==='active'}>
      <option value="">Choose a city</option>{data.cities.map(item=><option key={item.id} value={item.id}>{item.name}, {item.state}</option>)}
    </select></Field>
    <Field label="Assigned delivery zone"><select value={zone} onChange={event=>{setZone(event.target.value);setHub('')}} required={status==='active'}>
      <option value="">Choose a zone</option>{zones.map(item=><option key={item.id} value={item.id}>{item.name}</option>)}
    </select></Field>
    <Field label="Pickup hub"><select value={hub} onChange={event=>setHub(event.target.value)}>
      <option value="">No hub assigned</option>{hubs.map(item=><option key={item.id} value={item.id}>{item.name}</option>)}
    </select></Field>
    <label className="admin-check full"><input type="checkbox" name="available" defaultChecked={rider.available} disabled={status!=='active'}/> Available for new assignments</label>
    <details className="full"><summary>Bank details for payouts</summary>
      <div className="admin-form">
        <p className="full">{rider.bank_last4 ? `Account ending in ${rider.bank_last4}` : 'No payout account saved.'} Complete all three fields to replace bank details.</p>
        <Field label="Beneficiary"><input name="beneficiary" maxLength={120}/></Field>
        <Field label="Bank account number"><input name="bank_account" inputMode="numeric" maxLength={24}/></Field>
        <Field label="IFSC"><input name="ifsc" maxLength={11}/></Field>
        {rider.bank_last4 && <label className="admin-check full"><input name="clear_bank" type="checkbox"/> Clear saved bank details</label>}
      </div>
    </details>
    <div className="admin-actions full"><button className="admin-button primary" disabled={disabled}>Save rider details</button></div>
  </form>
}

function NetworkEditor({data,disabled,save}:{data:Directory;disabled:boolean;save:(action:string,details:Json)=>void}) {
  const [selectedZone,setSelectedZone] = useState('')
  const [selectedHub,setSelectedHub] = useState('')
  const zone = data.zones.find(item=>item.id===selectedZone)
  const hub = data.hubs.find(item=>item.id===selectedHub)
  return <section className="admin-panel">
    <h2>Cities, zones and pickup hubs</h2>
    <form className="admin-form admin-assignment-card" onSubmit={event=>submitForm(event,fields=>save('city',fields))}>
      <h3 className="full">Add a city</h3>
      <Field label="City"><input name="name" minLength={2} maxLength={100} required/></Field>
      <Field label="State"><input name="state" minLength={2} maxLength={100} required/></Field>
      <div className="admin-actions full"><button className="admin-button" disabled={disabled}>Add city</button></div>
    </form>
    <div className="admin-assignment-card">
      <Field label="Delivery zone"><select value={selectedZone} onChange={event=>setSelectedZone(event.target.value)}>
        <option value="">Add a zone</option>{data.zones.map(item=><option key={item.id} value={item.id}>{item.name} · {data.cities.find(city=>city.id===item.city_id)?.name}</option>)}
      </select></Field>
      <form key={zone?.id+String(zone?.pins)} className="admin-form" onSubmit={event=>submitForm(event,fields=>save('zone',{
        ...fields,id:zone?.id??'',pins:fields.pins.split(/[\s,]+/).filter(Boolean),
      }))}>
        {!zone && <Field label="City"><select name="parent" required defaultValue=""><option value="">Choose a city</option>
          {data.cities.map(item=><option key={item.id} value={item.id}>{item.name}, {item.state}</option>)}
        </select></Field>}
        <Field label="Zone name"><input name="name" minLength={2} maxLength={100} defaultValue={zone?.name} required/></Field>
        <Field label="Serviceable PIN codes"><textarea name="pins" maxLength={2000} defaultValue={zone?.pins.join(', ')} required/></Field>
        <div className="admin-actions full"><button className="admin-button" disabled={disabled}>{zone?'Save zone':'Add zone'}</button></div>
      </form>
    </div>
    <div className="admin-assignment-card">
      <Field label="Pickup hub"><select value={selectedHub} onChange={event=>setSelectedHub(event.target.value)}>
        <option value="">Add a pickup hub</option>{data.hubs.map(item=><option key={item.id} value={item.id}>{item.name} · {data.zones.find(zone=>zone.id===item.zone_id)?.name}</option>)}
      </select></Field>
      <form key={hub?.id} className="admin-form" onSubmit={event=>submitForm(event,fields=>save('hub',{...fields,id:hub?.id??''}))}>
        {!hub && <Field label="Hub zone"><select name="parent" required defaultValue=""><option value="">Choose a zone</option>
          {data.zones.map(item=><option key={item.id} value={item.id}>{item.name} · {data.cities.find(city=>city.id===item.city_id)?.name}</option>)}
        </select></Field>}
        <Field label="Hub name"><input name="name" minLength={2} maxLength={120} defaultValue={hub?.name} required/></Field>
        <Field label="Pickup address"><textarea name="address" minLength={4} maxLength={450} defaultValue={hub?.address} required/></Field>
        <Field label="Opens daily (India time)"><input type="time" name="opens_at" defaultValue={hub?.opens_at.slice(0,5)} required/></Field>
        <Field label="Closes daily (India time)"><input type="time" name="closes_at" defaultValue={hub?.closes_at.slice(0,5)} required/></Field>
        <div className="admin-actions full"><button className="admin-button" disabled={disabled}>{hub?'Save pickup hub':'Add pickup hub'}</button></div>
      </form>
    </div>
  </section>
}

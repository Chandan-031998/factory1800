import { useState, type FormEvent, type ReactNode } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useAdmin } from '../../context/AdminContext'
import { useAuth } from '../../context/AuthContext'
import { hasAdminMfa } from '../../lib/adminMfa'
import { requireSupabase } from '../../lib/supabase'
import { rupeesToPaise } from '../../services/logistics'
import { formatDeliveryWindow } from '../../services/sameDay'
import type { Json } from '../../types/database.types'

type Hub = {id:string;name:string;address:string;city:string;zone:string;pins:string[];opens_at:string;closes_at:string}
type Lane = {id:string;hub_id:string;method_code:string;enabled:boolean;next_day:boolean;cutoff:string;window_start:string;window_end:string;
  capacity:number;charge_paise:number;free_threshold_paise:number|null;rider_fee_paise:number}
type Origin = {variant_id:string;sku:string;hub_id:string;preparation_minutes:number;enabled:boolean}
type Data = {
  hubs:Hub[]
  methods:{code:string;name:string;origin:string}[]
  lanes:Lane[]
  origins:Origin[]
  riders:{id:string;name:string;limit:number|null;jobs:number}[]
  reservations:{order_id:string;order_number:string;rider:string;starts_at:string;ends_at:string;can_reassign:boolean}[]
}

const queryKey=['admin','same-day']
async function request<T>(action:string,details?:Json) {
  const {data,error}=await requireSupabase().rpc('core_hd2_admin',{action,details})
  if(error?.code==='PGRST202')throw new Error('Same-day delivery requires database migration 110.')
  if(error)throw new Error(error.message)
  return data as T
}
function Field({label,children}:{label:string;children:ReactNode}) {
  return <label className="admin-field">{label}{children}</label>
}
function fields(event:FormEvent<HTMLFormElement>) {
  event.preventDefault()
  return new FormData(event.currentTarget)
}
const value=(form:FormData,key:string)=>String(form.get(key)??'').trim()

export function SameDayDelivery() {
  const {isAdmin,can}=useAdmin()
  const {session}=useAuth()
  const enabled=hasAdminMfa(session)&&(isAdmin||can('settings.manage'))
  const [laneId,setLane]=useState('')
  const [originId,setOrigin]=useState('')
  const [validation,setValidation]=useState('')
  const client=useQueryClient()
  const query=useQuery({queryKey,queryFn:()=>request<Data>('read'),enabled,retry:false})
  const save=useMutation({mutationFn:({action,details}:{action:string;details:Json})=>request<{id:string}>(action,details),
    onSuccess:async({id},{action})=>{
      if(action==='lane')setLane(id)
      if(action==='origin')setOrigin(id)
      await client.invalidateQueries({queryKey})
    }})
  if(!enabled)return <p>Logistics settings access and authenticator verification are required.</p>
  if(!query.data)return <p role={query.error?'alert':'status'}>{query.error?.message??'Loading delivery settings…'}</p>
  const data=query.data
  const lane=data.lanes.find(item=>item.id===laneId)
  const origin=data.origins.find(item=>item.variant_id===originId)
  function submit(action:string,details:Json) {
    setValidation('')
    save.mutate({action,details})
  }
  return <>
    <section className="admin-panel">
      <h2>Delivery windows</h2>
      <p>Use a pickup hub and dispatch origin with the same name and city. The hub’s zone supplies the serviceable PINs.</p>
      {(validation||save.error)&&<p role="alert" className="admin-error">{validation||save.error?.message}</p>}
      {save.isSuccess&&!validation&&<p role="status">Changes saved.</p>}
      <Field label="Delivery window"><select value={laneId} onChange={e=>{setLane(e.target.value);save.reset();setValidation('')}}>
        <option value="">Add a window</option>
        {data.lanes.map(item=><option key={item.id} value={item.id}>{data.hubs.find(h=>h.id===item.hub_id)?.name} · {item.window_start.slice(0,5)}–{item.window_end.slice(0,5)} · {item.enabled?'Enabled':'Disabled'}</option>)}
      </select></Field>
      <form key={lane?.id??'new-lane'} className="admin-form admin-assignment-card" onSubmit={e=>{
        const form=fields(e)
        try {
          submit('lane',{id:lane?.id??'',hub_id:lane?.hub_id??value(form,'hub'),method_code:lane?.method_code??value(form,'method'),
            cutoff:value(form,'cutoff'),window_start:value(form,'window_start'),window_end:value(form,'window_end'),capacity:Number(value(form,'capacity')),
            charge_paise:rupeesToPaise(form.get('charge')),rider_fee_paise:rupeesToPaise(form.get('rider_fee')),
            free_threshold_paise:value(form,'threshold')?rupeesToPaise(form.get('threshold')):null,
            enabled:form.has('enabled'),next_day:form.has('next_day')})
        } catch(reason) {
          setValidation(reason instanceof Error?reason.message:'Check the delivery charges.')
        }
      }}>
        <Field label="Pickup hub"><select name="hub" defaultValue={lane?.hub_id??''} disabled={Boolean(lane)} required>
          <option value="">Choose a hub</option>{data.hubs.map(h=><option key={h.id} value={h.id}>{h.name} · {h.city}, {h.zone} · {h.opens_at.slice(0,5)}–{h.closes_at.slice(0,5)}</option>)}
        </select></Field>
        <Field label="Shipping method and origin"><select name="method" defaultValue={lane?.method_code??''} disabled={Boolean(lane)} required>
          <option value="">Choose a method</option>{data.methods.map(m=><option key={m.code} value={m.code}>{m.name} · {m.origin}</option>)}
        </select></Field>
        <Field label="Order cutoff (India time)"><input name="cutoff" type="time" defaultValue={lane?.cutoff.slice(0,5)} required/></Field>
        <Field label="Delivery window starts"><input name="window_start" type="time" defaultValue={lane?.window_start.slice(0,5)} required/></Field>
        <Field label="Delivery window ends"><input name="window_end" type="time" defaultValue={lane?.window_end.slice(0,5)} required/></Field>
        <Field label="Maximum active deliveries per window"><input name="capacity" type="number" min={1} max={10000} defaultValue={lane?.capacity??1} required/></Field>
        <Field label="Delivery charge (₹)"><input name="charge" type="number" min={0} step="0.01" defaultValue={(lane?.charge_paise??0)/100} required/></Field>
        <Field label="Free delivery threshold (₹, optional)"><input name="threshold" type="number" min={0} step="0.01" defaultValue={lane?.free_threshold_paise==null?'':lane.free_threshold_paise/100}/></Field>
        <Field label="Rider fee per order (₹)"><input name="rider_fee" type="number" min={0} step="0.01" defaultValue={(lane?.rider_fee_paise??0)/100} required/></Field>
        <label className="admin-check full"><input name="enabled" type="checkbox" defaultChecked={lane?.enabled}/> Enable this same-day window</label>
        <label className="admin-check full"><input name="next_day" type="checkbox" defaultChecked={lane?.next_day}/> Offer this window the next day when today is unavailable</label>
        <div className="admin-actions full"><button className="admin-button primary" disabled={save.isPending}>Save delivery window</button></div>
      </form>
      {data.hubs.length>0&&<details className="admin-assignment-card"><summary>Hub operating hours and serviceable PINs</summary>
        <p>Edit these in Rider Management under Cities, zones and pickup hubs.</p>
        {data.hubs.map(h=><p key={h.id}>{h.name} · {h.city}, {h.zone} · {h.opens_at.slice(0,5)}–{h.closes_at.slice(0,5)} · {h.pins.join(', ')}</p>)}
      </details>}
    </section>
    <section className="admin-panel">
      <h2>Local stock and preparation</h2>
      <p>Assign each SKU only to the hub that holds its available stock.</p>
      <Field label="Configured SKU"><select value={originId} onChange={e=>{setOrigin(e.target.value);save.reset()}}>
        <option value="">Add a SKU</option>{data.origins.map(o=><option value={o.variant_id} key={o.variant_id}>{o.sku}</option>)}
      </select></Field>
      <form key={origin?.variant_id??'new-sku'} className="admin-form" onSubmit={e=>{
        const form=fields(e)
        submit('origin',{sku:value(form,'sku'),hub_id:value(form,'hub'),preparation_minutes:Number(value(form,'minutes')),enabled:form.has('enabled')})
      }}>
        <Field label="Variant SKU"><input name="sku" maxLength={120} defaultValue={origin?.sku} readOnly={Boolean(origin)} required/></Field>
        <Field label="Stock pickup hub"><select name="hub" defaultValue={origin?.hub_id??''} required>
          <option value="">Choose a hub</option>{data.hubs.map(h=><option key={h.id} value={h.id}>{h.name} · {h.city}</option>)}
        </select></Field>
        <Field label="Preparation time per item (minutes)"><input name="minutes" type="number" min={0} max={1440} defaultValue={origin?.preparation_minutes??0} required/></Field>
        <label className="admin-check full"><input name="enabled" type="checkbox" defaultChecked={origin?.enabled??true}/> Use this SKU for local delivery</label>
        <div className="admin-actions full"><button className="admin-button primary" disabled={save.isPending}>Save local stock rule</button></div>
      </form>
    </section>
    <section className="admin-panel">
      <h2>Rider capacity</h2>
      {data.riders.length===0&&<p>No managed riders are configured.</p>}
      {data.riders.map(r=><form className="admin-toolbar" key={r.id+String(r.limit)} onSubmit={e=>{
        const form=fields(e)
        submit('limit',{id:r.id,max_active:Number(value(form,'maximum'))})
      }}>
        <Field label={`${r.name} · ${r.jobs} active jobs`}><input name="maximum" aria-label={`Maximum active jobs for ${r.name}`}
          type="number" min={0} max={100} defaultValue={r.limit??0} required/></Field>
        <button className="admin-button" disabled={save.isPending}>Save job limit</button>
      </form>)}
      <h3>Upcoming and active reservations</h3>
      {data.reservations.length===0&&<p>No active delivery reservations.</p>}
      {data.reservations.map(r=><div key={r.order_id} className="admin-toolbar">
        <span>{r.order_number} · {r.rider} · {formatDeliveryWindow(r)}</span>
        {r.can_reassign&&<button type="button" className="admin-button" disabled={save.isPending} onClick={()=>submit('reassign',{id:r.order_id})}>Find replacement rider</button>}
      </div>)}
      {save.error&&<p role="alert" className="admin-error">{save.error.message}</p>}
    </section>
  </>
}

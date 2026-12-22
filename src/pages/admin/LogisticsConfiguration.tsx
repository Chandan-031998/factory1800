import {useState,type FormEvent} from 'react'
import {useMutation,useQuery,useQueryClient} from '@tanstack/react-query'
import {coreFulfilment} from '../../services/coreFulfilment'
import {logistics,rupeesToPaise,type Cover,type Origin,type Rate} from '../../services/logistics'
import type {Json} from '../../types/database.types'

export function CoverageSettings() {
  const client=useQueryClient()
  const [editing,setEditing]=useState<Cover|'new'|null>(null)
  const [origin,setOrigin]=useState<Origin|'new'|null>(null)
  const config=useQuery({queryKey:['admin','logistics-config'],queryFn:()=>logistics.config()})
  const shipping=useQuery({queryKey:['admin','shipping-configuration'],queryFn:()=>coreFulfilment.settings()})
  const save=useMutation({mutationFn:({action,details}:{action:string;details:Json})=>logistics.config(action,details),onSuccess:()=>{
    setEditing(null);setOrigin(null)
    void client.invalidateQueries({queryKey:['admin','logistics-config']})
    void client.invalidateQueries({queryKey:['admin','delivery-partner-options']})
    void client.invalidateQueries({queryKey:['checkout-quote']})
  }})
  function submit(event:FormEvent<HTMLFormElement>,action:'origin'|'coverage') {
    event.preventDefault()
    const form=new FormData(event.currentTarget)
    const fields=Object.fromEntries(form.entries()) as Record<string,string>
    save.mutate({action,details:action==='origin'?fields:{...fields,id:editing&&editing!=='new'?editing.id:null,
      prepaid:form.has('prepaid'),active:form.has('active')}})
  }
  const error=config.error??shipping.error??save.error
  const row=editing==='new'?null:editing
  const pickup=origin==='new'?null:origin
  return <section className="admin-panel">
    <h2>Verified pickup origins and coverage</h2>
    <p>Each shipping method can have one pickup origin. Add a confirmed destination route for each eligible partner. The country is India.</p>
    {error&&<p role="alert" className="admin-error">{error.message}</p>}
    {save.isSuccess&&<p role="status">Logistics coverage saved.</p>}
    {(config.isPending||shipping.isPending)&&<p role="status">Loading coverage…</p>}
    <div className="admin-actions">
      <button type="button" className="admin-button" onClick={()=>setOrigin('new')}>Configure pickup origin</button>
      <button type="button" className="admin-button primary" disabled={!config.data?.origins.length}
        onClick={()=>setEditing('new')}>Add serviceable location</button>
    </div>
    {origin&&<form className="admin-form admin-assignment-card" key={pickup?.method_code??'new-origin'} onSubmit={e=>submit(e,'origin')}>
      <label className="admin-field">Shipping method<select required name="method_code" defaultValue={pickup?.method_code??''}>
        <option value="">Select method</option>{shipping.data?.methods.map(method=><option key={method.code} value={method.code}>{method.name}</option>)}
      </select></label>
      <label className="admin-field">Pickup location<input required name="name" maxLength={160} defaultValue={pickup?.name}/></label>
      <label className="admin-field">Origin city<input required name="city" maxLength={100} defaultValue={pickup?.city}/></label>
      <label className="admin-field">Origin state<input required name="state" maxLength={100} defaultValue={pickup?.state}/></label>
      <button className="admin-button primary" disabled={save.isPending}>Save pickup origin</button>
    </form>}
    {config.data?.origins.map(item=><p key={item.method_code}>{item.method_code} · {item.name} · {item.city}, {item.state}{' '}
      <button type="button" className="admin-button" onClick={()=>setOrigin(item)}>Edit pickup origin</button></p>)}
    {editing&&<form className="admin-form admin-assignment-card" key={row?.id??'new-location'} onSubmit={e=>submit(e,'coverage')}>
      <label className="admin-field">Method and pickup origin<select required name="method_code" defaultValue={row?.method_code??''}>
        <option value="">Select method</option>{config.data?.origins.map(item=><option key={item.method_code} value={item.method_code}>{item.method_code} · {item.name}</option>)}
      </select></label>
      <label className="admin-field">Delivery partner<select required name="partner_id" defaultValue={row?.partner_id??''}>
        <option value="">Select partner</option>{config.data?.partners.map(partner=><option key={partner.id} value={partner.id}>{partner.name}</option>)}
      </select></label>
      <label className="admin-field">Destination state<input required name="state" maxLength={100} defaultValue={row?.state}/></label>
      <label className="admin-field">Destination city<input required name="city" maxLength={100} defaultValue={row?.city}/></label>
      <label className="admin-field">Area<input name="area" maxLength={160} defaultValue={row?.area}/></label>
      <label className="admin-field">PIN code<input required name="pin" pattern="[1-9][0-9]{5}" inputMode="numeric" maxLength={6} defaultValue={row?.pin}/></label>
      <label className="admin-field">Priority<select name="priority" defaultValue={row?.priority??'primary'}>
        <option value="primary">Primary</option><option value="backup">Backup</option>
      </select></label>
      <label className="admin-field">Delivery capability<select name="capability" defaultValue={row?.capability??'local'}>
        <option value="local">Local</option><option value="intercity">Intercity</option><option value="interstate">Interstate</option>
      </select></label>
      <label className="admin-field">Minimum days<input required type="number" name="days_min" min="0" max="60" defaultValue={row?.days_min??1}/></label>
      <label className="admin-field">Maximum days<input required type="number" name="days_max" min="0" max="60" defaultValue={row?.days_max??3}/></label>
      <label><input type="checkbox" name="prepaid" defaultChecked={row?.prepaid??true}/> Prepaid available</label>
      <label><input type="checkbox" name="active" defaultChecked={row?.active??true}/> Active coverage</label>
      <button className="admin-button primary" disabled={save.isPending}>Save serviceable location</button>
    </form>}
    {config.data?.coverage.length===0&&<p>No explicit coverage records. Methods without an origin use their existing local coverage.</p>}
    {!!config.data?.coverage.length&&<div className="admin-table-wrap"><table className="admin-table">
      <thead><tr><th>Destination</th><th>Method</th><th>Partner</th><th>Priority</th><th>Capability</th><th>Status</th><th>Action</th></tr></thead>
      <tbody>{config.data.coverage.map(item=><tr key={item.id}>
        <td>{item.city}, {item.state} · {item.pin} {item.area}</td><td>{item.method_code}</td>
        <td>{config.data?.partners.find(partner=>partner.id===item.partner_id)?.name}</td>
        <td>{item.priority}</td><td>{item.capability}</td><td>{item.active?(item.prepaid?'Prepaid':'Active, prepaid off'):'Inactive'}</td>
        <td><button type="button" className="admin-button" onClick={()=>setEditing(item)}>Edit location</button></td>
      </tr>)}</tbody>
    </table></div>}
  </section>
}

export function RateOverrides() {
  const [selected,setSelected]=useState<Rate|'new'|null>(null)
  const client=useQueryClient()
  const shipping=useQuery({queryKey:['admin','shipping-configuration'],queryFn:()=>coreFulfilment.settings()})
  const rates=useQuery({queryKey:['admin','logistics-rates'],queryFn:()=>logistics.rates()})
  const available=['standard','express','local'].filter(code=>shipping.data&&!shipping.data.methods.some(method=>method.code===code))
  const add=useMutation({mutationFn:logistics.addMethod,onSuccess:()=>client.invalidateQueries({queryKey:['admin','shipping-configuration']})})
  const save=useMutation({mutationFn:(form:FormData)=>{
    const value=(name:string)=>String(form.get(name)??'').trim()
    return logistics.rates({id:selected&&selected!=='new'?selected.id:null,method_code:value('method_code'),
      state:value('state'),city:value('city'),pin:value('pin'),minimum_grams:Number(value('minimum_grams')),
      charge_paise:rupeesToPaise(form.get('charge_paise')),
      free_threshold_paise:value('free_threshold_paise')?rupeesToPaise(form.get('free_threshold_paise')):null,
      active:form.has('active')})
  },onSuccess:()=>{
    setSelected(null)
    void client.invalidateQueries({queryKey:['admin','logistics-rates']})
    void client.invalidateQueries({queryKey:['checkout-quote']})
  }})
  const row=selected==='new'?null:selected
  const error=rates.error??save.error??shipping.error??add.error
  return <section className="admin-panel">
    <h2>Location and weight rate overrides</h2>
    <p>PIN rates take precedence over city rates. For the same destination, the highest applicable minimum weight wins. Leave city, state and PIN blank for a method-wide tier.</p>
    {error&&<p role="alert" className="admin-error">{error.message}</p>}
    {rates.isPending&&<p role="status">Loading shipping rates…</p>}
    {save.isSuccess&&<p role="status">Shipping rate saved.</p>}
    <div className="admin-actions">
      <button type="button" className="admin-button primary" onClick={()=>setSelected('new')}>Add rate override</button>
      {available.map(code=><button type="button" className="admin-button" key={code} disabled={add.isPending}
        onClick={()=>add.mutate(code)}>Add {code} delivery method</button>)}
    </div>
    {rates.data?.length===0&&<p>No rate overrides. Checkout uses the shipping method’s base rate.</p>}
    {rates.data?.map(rate=><p key={rate.id}>
      {rate.method_code} · {rate.pin||rate.city||'All covered destinations'} · From {rate.minimum_grams} g · ₹{(rate.charge_paise/100).toFixed(2)}
      {' · '}{rate.active?'Active':'Inactive'}{' '}
      <button type="button" className="admin-button" onClick={()=>setSelected(rate)}>Edit rate</button>
    </p>)}
    {selected&&<form className="admin-form admin-assignment-card" key={row?.id??'new-rate'} onSubmit={e=>{e.preventDefault();save.mutate(new FormData(e.currentTarget))}}>
      <label className="admin-field">Delivery method<select name="method_code" required defaultValue={row?.method_code??''}>
        <option value="">Select method</option>{shipping.data?.methods.map(method=><option key={method.code} value={method.code}>{method.name}</option>)}
      </select></label>
      <label className="admin-field">Destination state<input name="state" maxLength={100} defaultValue={row?.state}/></label>
      <label className="admin-field">Destination city<input name="city" maxLength={100} defaultValue={row?.city}/></label>
      <label className="admin-field">Destination PIN<input name="pin" pattern="[1-9][0-9]{5}" maxLength={6} defaultValue={row?.pin}/></label>
      <label className="admin-field">Minimum cart weight (g)<input type="number" name="minimum_grams" min="0" max="100000000" required defaultValue={row?.minimum_grams??0}/></label>
      <label className="admin-field">Shipping charge (₹)<input type="number" name="charge_paise" min="0" max="21474836.47" step=".01" required defaultValue={(row?.charge_paise??0)/100}/></label>
      <label className="admin-field">Free shipping threshold (₹)<input type="number" name="free_threshold_paise" min="0" max="21474836.47" step=".01"
        defaultValue={row?.free_threshold_paise!=null?row.free_threshold_paise/100:''}/></label>
      <label><input type="checkbox" name="active" defaultChecked={row?.active??true}/> Active rate</label>
      <button className="admin-button primary" disabled={save.isPending}>Save rate</button>
      <button type="button" className="admin-button" onClick={()=>setSelected(null)}>Cancel</button>
    </form>}
  </section>
}

export function LogisticsPreferences() {
  const client=useQueryClient()
  const settings=useQuery({queryKey:['admin','logistics-preferences'],queryFn:()=>logistics.preferences()})
  const shipping=useQuery({queryKey:['admin','shipping-configuration'],queryFn:()=>coreFulfilment.settings()})
  const save=useMutation({mutationFn:(form:FormData)=>logistics.preferences({
    default_method:String(form.get('method')??''),
    tracking_prefix:String(form.get('prefix')??''),
    default_packaging_paise:rupeesToPaise(form.get('packaging')),
    require_handover_evidence:form.has('handover'),
    require_delivery_evidence:form.has('delivery'),
  }),onSuccess:data=>{
    client.setQueryData(['admin','logistics-preferences'],data)
    void client.invalidateQueries({queryKey:['shipping-methods']})
  }})
  const config=settings.data
  const error=settings.error??shipping.error??save.error
  return <section className="admin-panel">
    <h2>Tracking, packaging and evidence</h2>
    {error&&<p role="alert" className="admin-error">{error.message}</p>}
    {settings.isPending&&<p role="status">Loading logistics preferences…</p>}
    {save.isSuccess&&<p role="status">Logistics preferences saved.</p>}
    {config&&<form className="admin-form" key={JSON.stringify(config)} onSubmit={event=>{event.preventDefault();save.mutate(new FormData(event.currentTarget))}}>
      <label className="admin-field">Default shipping method<select name="method" defaultValue={config.default_method??''}>
        <option value="">First active method</option>{shipping.data?.methods.filter(method=>method.is_active)
          .map(method=><option key={method.code} value={method.code}>{method.name}</option>)}
      </select></label>
      <label className="admin-field">Tracking prefix<input name="prefix" required maxLength={16} pattern="[A-Za-z0-9\-]{2,15}-" defaultValue={config.tracking_prefix}/></label>
      <label className="admin-field">Default packaging cost (₹)<input name="packaging" required type="number" min="0" max="21474836.47" step=".01" defaultValue={config.default_packaging_paise/100}/></label>
      <label><input name="handover" type="checkbox" defaultChecked={config.require_handover_evidence}/> Require uploaded proof of handover</label>
      <label><input name="delivery" type="checkbox" defaultChecked={config.require_delivery_evidence}/> Require uploaded proof of delivery</label>
      <p className="full">Parcel weight is recorded in grams and dimensions in millimetres. Shipment statuses follow the existing controlled workflow.</p>
      <button className="admin-button primary" disabled={save.isPending}>Save logistics preferences</button>
    </form>}
  </section>
}

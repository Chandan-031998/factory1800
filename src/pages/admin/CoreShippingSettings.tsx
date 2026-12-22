import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { coreFulfilment, type ShippingMethod } from '../../services/coreFulfilment'
import { rupeesToPaise } from '../../services/logistics'
import type { Json } from '../../types/database.types'

const key=['admin','shipping-configuration']

export function CoreShippingSettings({section='all'}:{section?:'all'|'rates'|'settings'}) {
  const client=useQueryClient()
  const config=useQuery({queryKey:key,queryFn:()=>coreFulfilment.settings(),retry:false})
  const save=useMutation({
    mutationFn:(change:Json)=>coreFulfilment.settings(change),
    onSuccess:data=>{
      client.setQueryData(key,data)
      void client.invalidateQueries({queryKey:['shipping-methods']})
      void client.invalidateQueries({queryKey:['checkout-quote']})
    },
  })
  const settings=config.data
  return <section className="admin-panel">
    <h2>{section==='rates'?'Delivery methods and customer charges':'Shipping and platform pilot'}</h2>
    {config.isPending&&<p role="status">Loading shipping configuration…</p>}
    {(config.error??save.error)&&<p role="alert" className="admin-error">{(config.error??save.error)?.message}</p>}
    {save.isSuccess&&<p role="status">Shipping configuration saved.</p>}
    {settings&&<>
      {section!=='settings'&&settings.methods.map(method=><ShippingMethodForm key={JSON.stringify(method)} method={method}
        busy={save.isPending} save={change=>save.mutate(change)}/>)}
      {section!=='rates'&&<form className="admin-form" key={JSON.stringify([settings.enabled,settings.cod_enabled,settings.products])}
        onSubmit={event=>{
          event.preventDefault()
          const form=new FormData(event.currentTarget)
          save.mutate({kind:'pilot',enabled:form.has('enabled'),cod_enabled:form.has('cod'),
            products:String(form.get('products')??'').trim().split(/[\s,]+/).filter(Boolean)})
        }}>
        <label className="admin-check full"><input name="cod" type="checkbox" defaultChecked={settings.cod_enabled}/>Allow Cash on Delivery at checkout</label>
        <label className="admin-check full"><input name="enabled" type="checkbox" defaultChecked={settings.enabled}/>Enable the platform fulfilment pilot for new orders</label>
        <label className="admin-field full">Approved platform product IDs
          <textarea name="products" rows={4} defaultValue={settings.products.join('\n')} placeholder="One product ID per line"/>
        </label>
        <button className="admin-button primary" disabled={save.isPending}>Save pilot settings</button>
      </form>}
    </>}
  </section>
}

function ShippingMethodForm({method,busy,save}:{method:ShippingMethod;busy:boolean;save:(change:Json)=>void}) {
  return <form className="admin-form admin-assignment-card" onSubmit={event=>{
    event.preventDefault()
    const form=new FormData(event.currentTarget)
    const threshold=String(form.get('threshold')??'')
    const cod=new Set(String(form.get('cod_pins')??'').trim().split(/[\s,]+/).filter(Boolean))
    const pins=new Set([...String(form.get('pins')??'').trim().split(/[\s,]+/).filter(Boolean),...cod])
    save({kind:'method',code:method.code,is_active:form.has('active'),
      charge_paise:rupeesToPaise(form.get('charge')),free_threshold_paise:threshold?rupeesToPaise(threshold):null,
      estimated_days_min:Number(form.get('minimum_days')),estimated_days_max:Number(form.get('maximum_days')),
      pins:[...pins].map(pin=>({pin,cod_enabled:cod.has(pin)}))})
  }}>
    <h3 className="full">{method.name}</h3>
    <label className="admin-check full"><input name="active" type="checkbox" defaultChecked={method.is_active}/>Active method</label>
    <label className="admin-field">Shipping charge (₹)<input name="charge" type="number" min="0" max="21474836.47" step="0.01" defaultValue={method.charge_paise/100} required/></label>
    <label className="admin-field">Free shipping threshold (₹)<input name="threshold" type="number" min="0" max="21474836.47" step="0.01" defaultValue={method.free_threshold_paise===null?'':method.free_threshold_paise/100}/></label>
    <label className="admin-field">Minimum estimated delivery days<input name="minimum_days" type="number" min="0" max="60" required defaultValue={method.estimated_days_min}/></label>
    <label className="admin-field">Maximum estimated delivery days<input name="maximum_days" type="number" min="0" max="60" required defaultValue={method.estimated_days_max}/></label>
    <label className="admin-field">Verified delivery PINs<textarea name="pins" rows={4} defaultValue={method.pins.map(rule=>rule.pin).join('\n')}/></label>
    <label className="admin-field">Verified COD PINs<textarea name="cod_pins" rows={4} defaultValue={method.pins.filter(rule=>rule.cod_enabled).map(rule=>rule.pin).join('\n')}/></label>
    <button className="admin-button" disabled={busy}>Save {method.name}</button>
  </form>
}

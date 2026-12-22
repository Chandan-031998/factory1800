import { Link, Navigate, useLocation } from 'react-router-dom'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Save } from 'lucide-react'
import { adminDataService } from '../../services/adminData'
import type { Json } from '../../types/database.types'

const fields = [
  ['business_logo','Business logo path','text'],
  ['favicon','Favicon path','text'],
  ['currency','Currency','text'],
  ['order_confirmation_email_enabled','Send order confirmation emails','checkbox'],
  ['return_window_days','Return window (days)','number'],
  ['maintenance_mode','Store maintenance mode','checkbox'],
] as const

export default function AdminSettings() {
  const {hash}=useLocation()
  if(hash==='#delivery-partners')return <Navigate replace to="/admin/logistics/partners"/>
  return <StoreSettings/>
}

function StoreSettings() {
  const client = useQueryClient()
  const key = ['admin','settings']
  const query = useQuery({ queryKey:key,queryFn:adminDataService.settings })
  const settings = new Map(query.data?.map(item => [item.key,item]))
  const save = useMutation({
    mutationFn:async (values:Record<string,Json>) => {
      for (const [key,value] of Object.entries(values)) {
        const setting = settings.get(key)
        await adminDataService.saveSetting(key,value,setting?.is_public ?? false,setting?.description ?? undefined)
      }
    },
    onSuccess:() => {
      void client.invalidateQueries({ queryKey:key })
      void client.invalidateQueries({ queryKey:['public-return-window'] })
    },
  })
  return <>
    <header className="admin-page-header"><div><h1>Store settings</h1>
      <div className="business-actions"><Link to="/admin/settings/business-legal">Business &amp; Legal Information</Link><Link to="/admin/settings/seo">SEO Management</Link></div>
    </div></header>
    <section className="admin-panel">
      {query.isPending && <p role="status">Loading store settings…</p>}
      {query.error && <p className="admin-error" role="alert">{query.error.message}</p>}
      {query.data && <form className="admin-form" onSubmit={event => {
        event.preventDefault()
        const form = new FormData(event.currentTarget)
        const values:Record<string,Json> = {}
        for (const [key,,type] of fields) {
          const raw = form.get(key)
          const value = type === 'checkbox' ? raw === 'on' : type === 'number' ? raw ? Number(raw) : null : String(raw ?? '')
          if (settings.get(key)?.value !== value && (settings.has(key) || (value !== '' && value !== null && value !== false))) values[key] = value
        }
        save.mutate(values)
      }}>
        {fields.map(([key,label,type]) => <label className="admin-field" key={key}>{label}
          {type === 'checkbox' ? <span><input name={key} type="checkbox" defaultChecked={settings.get(key)?.value === true}/> Enabled</span>
            : <input name={key} type={type} min={type === 'number' ? 0 : undefined} defaultValue={String(settings.get(key)?.value ?? '')}/>}
        </label>)}
        <button className="admin-button primary" disabled={save.isPending}><Save/>{save.isPending ? 'Saving…' : 'Save settings'}</button>
        {save.error && <p className="admin-error" role="alert">{save.error.message}</p>}
        {save.isSuccess && <p className="admin-notice" role="status">Settings saved and audit logged.</p>}
      </form>}
    </section>
  </>
}

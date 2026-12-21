import { useState, type FormEvent } from 'react'
import { useMutation } from '@tanstack/react-query'
import { adminDataService, type AdminRow } from '../../services/adminData'
import { storefrontLink } from '../../lib/storefrontLink'
import { storageService } from '../../services/storage'
import { VendorDialog } from './vendors/shared'

export type BannerAction = {type:'create'}|{ type: 'edit' | 'delete'; banner: AdminRow }

export function BannerImage({ path, alt }: { path: string; alt: string }) {
  return path ? <BannerImagePreview key={path} path={path} alt={alt} /> : <span>No image</span>
}

function BannerImagePreview({ path, alt }: { path: string; alt: string }) {
  const [failed, setFailed] = useState(false)
  return failed ? <span>Image unavailable</span> : (
    <img className="admin-banner-image" src={storageService.publicUrl('website-banners', path)}
      alt={alt} loading="lazy" onError={() => setFailed(true)} />
  )
}

const optionalFields = [
  ['heading', 'Headline'], ['body', 'Description'],
  ['link_label', 'CTA label'], ['link_url', 'CTA URL'],
] as const

export function BannerRecordDialog({ action, close, saved }: {
  action: BannerAction; close: () => void; saved: () => Promise<void>
}) {
  const type=action.type
  const banner:AdminRow=type==='create'?{id:''}:action.banner
  const name = String(banner.name ?? '')
  const imagePath = String(banner.image_path ?? '')
  const mobilePath = String(banner.mobile_image_path ?? '')
  const mutation = useMutation({
    mutationFn: async (form: FormData) => {
      if (type === 'delete') return adminDataService.deleteBanner(banner.id)

      const text = (key: string) => String(form.get(key) ?? '').trim()
      const date=(key:string)=>text(key)?new Date(text(key)).toISOString():null
      const values = {
        name: text('name'),
        placement: text('placement'),
        image_path: text('image_path'),
        mobile_image_path: text('mobile_image_path') || null,
        sort_order: Number(form.get('sort_order')),
        starts_at:date('starts_at'),ends_at:date('ends_at'),
        ...Object.fromEntries(optionalFields.map(([key]) => [key, text(key) || null])),
      }
      if (!values.name || !values.placement || !values.image_path) {
        throw new Error('Enter a name, placement and image path.')
      }
      if(text('link_url')&&!storefrontLink(text('link_url')))throw new Error('Use a local path or HTTPS link.')
      if(type==='create')await adminDataService.createResource('banners',{...values,is_published:false})
      else await adminDataService.updateResource('banners',banner.id,values)
    },
    onSuccess: saved,
  })

  const submit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault()
    mutation.mutate(new FormData(event.currentTarget))
  }

  const deleting = type === 'delete'
  return (
    <VendorDialog title={deleting?'Delete banner':type==='create'?'Create banner':'Edit banner'} close={close} busy={mutation.isPending} wide={!deleting}>
      <form className="admin-form" onSubmit={submit}>
        {deleting ? <p className="full">Delete “{name}” from the banner list and storefront? This action cannot be undone.</p> : <>
          <label className="admin-field">Name<input name="name" defaultValue={name} required /></label>
          <label className="admin-field">Placement<input name="placement" defaultValue={String(banner.placement ?? 'hero')} required /></label>
          <div className="admin-field">
            <label className="admin-field">Image path or URL<input name="image_path" defaultValue={imagePath} required /></label>
            <BannerImage path={imagePath} alt="Current banner image" />
          </div>
          <div className="admin-field">
            <label className="admin-field">Mobile image path or URL<input name="mobile_image_path" defaultValue={mobilePath} /></label>
            {mobilePath && <BannerImage path={mobilePath} alt="Current mobile banner image" />}
          </div>
          {optionalFields.map(([key, label]) => <label key={key} className="admin-field">{label}
            <input name={key} defaultValue={String(banner[key] ?? '')} />
          </label>)}
          <label className="admin-field">Starts<input type="datetime-local" name="starts_at" defaultValue={localDate(banner.starts_at)}/></label>
          <label className="admin-field">Ends<input type="datetime-local" name="ends_at" defaultValue={localDate(banner.ends_at)}/></label>
          <label className="admin-field">Sort order
            <input name="sort_order" type="number" step="1" defaultValue={Number(banner.sort_order ?? 0)} required />
          </label>
        </>}
        {mutation.error && <p className="admin-error full" role="alert">{mutation.error.message}</p>}
        <div className="admin-actions full">
          <button type="button" className="admin-button" onClick={close} disabled={mutation.isPending}>Cancel</button>
          <button className={`admin-button ${deleting ? 'danger' : 'primary'}`} disabled={mutation.isPending}>
            {deleting ? (mutation.isPending ? 'Deleting…' : 'Delete banner') : (mutation.isPending ? 'Saving…' : 'Save changes')}
          </button>
        </div>
      </form>
    </VendorDialog>
  )
}

function localDate(value:unknown) {
  if(typeof value!=='string')return ''
  const date=new Date(value)
  return Number.isNaN(date.getTime())?'':new Date(date.getTime()-date.getTimezoneOffset()*60000).toISOString().slice(0,16)
}

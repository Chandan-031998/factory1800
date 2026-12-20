import { useState, type FormEvent } from 'react'
import { useMutation } from '@tanstack/react-query'
import { adminDataService, type AdminRow } from '../../services/adminData'
import { storageService } from '../../services/storage'
import { VendorDialog } from './vendors/shared'

export type BannerAction = { type: 'edit' | 'delete'; banner: AdminRow }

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
  const { banner, type } = action
  const name = String(banner.name ?? '')
  const imagePath = String(banner.image_path ?? '')
  const mobilePath = String(banner.mobile_image_path ?? '')
  const mutation = useMutation({
    mutationFn: async (form: FormData) => {
      if (type === 'delete') return adminDataService.deleteBanner(banner.id)

      const text = (key: string) => String(form.get(key) ?? '').trim()
      const values = {
        name: text('name'),
        placement: text('placement'),
        image_path: text('image_path'),
        mobile_image_path: text('mobile_image_path') || null,
        sort_order: Number(form.get('sort_order')),
        ...Object.fromEntries(optionalFields.map(([key]) => [key, text(key) || null])),
      }
      if (!values.name || !values.placement || !values.image_path) {
        throw new Error('Enter a name, placement and image path.')
      }
      await adminDataService.updateResource('banners', banner.id, values)
    },
    onSuccess: saved,
  })

  const submit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault()
    mutation.mutate(new FormData(event.currentTarget))
  }

  const deleting = type === 'delete'
  return (
    <VendorDialog title={deleting ? 'Delete banner' : 'Edit banner'} close={close} busy={mutation.isPending} wide={!deleting}>
      <form className="admin-form" onSubmit={submit}>
        {deleting ? <p className="full">Delete “{name}” from the banner list and storefront? This action cannot be undone.</p> : <>
          <label className="admin-field">Name<input name="name" defaultValue={name} required /></label>
          <label className="admin-field">Placement<input name="placement" defaultValue={String(banner.placement ?? '')} required /></label>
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

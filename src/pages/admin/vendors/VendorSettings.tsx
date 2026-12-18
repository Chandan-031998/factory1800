import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { Link } from 'react-router-dom'
import { updateVendorStorage, vendorQueryKey, vendorStorageSettings } from '../../../services/vendorAdmin'
import { VendorHeading, VendorLoading, VendorRefresh } from './shared'

function StorageForm({ settings, refresh }: {
  settings: Awaited<ReturnType<typeof vendorStorageSettings>>
  refresh: () => Promise<unknown>
}) {
  const [documents,setDocuments] = useState(settings.documents??'')
  const [media,setMedia] = useState(settings.media??'')
  const [saving,setSaving] = useState(false)
  const [error,setError] = useState('')
  const [saved,setSaved] = useState(false)
  const unchanged = documents===(settings.documents??'') && media===(settings.media??'')

  async function save() {
    setSaving(true)
    setError('')
    setSaved(false)
    try {
      await updateVendorStorage(documents,media)
      await refresh()
      setSaved(true)
    } catch (problem) {
      setError(problem instanceof Error?problem.message:'Storage settings could not be saved.')
    } finally {
      setSaving(false)
    }
  }

  return <form className="admin-form" onSubmit={event=>{event.preventDefault();void save()}}>
    {!settings.private_buckets.length && <p className="admin-notice full">No eligible private Seller Central buckets exist in this project.</p>}
    <label className="admin-field">Verification documents<select value={documents} onChange={event=>setDocuments(event.target.value)} disabled={saving}>
      <option value="">Unconfigured</option>{settings.private_buckets.filter(bucket=>bucket!==media).map(bucket=><option key={bucket}>{bucket}</option>)}
    </select></label>
    <label className="admin-field">Draft product media<select value={media} onChange={event=>setMedia(event.target.value)} disabled={saving}>
      <option value="">Unconfigured</option>{settings.private_buckets.filter(bucket=>bucket!==documents).map(bucket=><option key={bucket}>{bucket}</option>)}
    </select></label>
    {error&&<p className="admin-error full" role="alert">{error}</p>}
    {saved&&<p className="full" role="status">Storage settings saved.</p>}
    <div className="admin-actions full"><button className="admin-button primary" type="submit" disabled={saving||unchanged}>
      {saving?'Saving…':'Save storage settings'}
    </button></div>
  </form>
}

export default function VendorSettings() {
  const settings = useQuery({queryKey:[...vendorQueryKey,'storage'],queryFn:vendorStorageSettings,retry:false})
  return <>
    <VendorHeading title="Vendor Settings"><VendorRefresh refresh={()=>void settings.refetch()} fetching={settings.isFetching} /></VendorHeading>
    <section className="admin-panel admin-vendor-panel" aria-labelledby="vendor-account-review">
      <header><h2 id="vendor-account-review">Vendor account review</h2></header>
      <div className="admin-vendor-actions">
        <Link className="admin-button" to="/admin/vendors">All Vendors</Link>
        <Link className="admin-button" to="/admin/vendors/approvals">Pending Approvals</Link>
        <Link className="admin-button" to="/admin/vendors/documents">Document Verification</Link>
      </div>
    </section>
    {settings.isLoading&&<VendorLoading />}
    {settings.isError&&<p className="admin-error" role="alert">{settings.error.message}</p>}
    {settings.data&&<section className="admin-panel admin-vendor-panel">
      <header><h2>Private Seller Central storage</h2></header>
      <StorageForm settings={settings.data} refresh={settings.refetch} />
    </section>}
    <section className="admin-panel admin-vendor-panel">
      <header><h2>Category verification requirements</h2><Link to="/admin/categories">Manage categories</Link></header>
      <p>Edit a category to set the Seller Central document types required for verification.</p>
    </section>
  </>
}

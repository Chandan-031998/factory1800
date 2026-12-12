import { useState } from 'react'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { ExternalLink } from 'lucide-react'
import {
  productReviewActions, reviewVendorProduct, signVendorProductMedia, vendorProductMedia, vendorQueryKey,
  type ProductReviewAction, type ProductReviewMedia,
} from '../../../services/vendorAdmin'
import { VendorDialog, VendorEmpty, VendorLoading } from './shared'

function ProductReviewDialog({ product, action, close }: {
  product: string; action: ProductReviewAction; close: () => void
}) {
  const client = useQueryClient()
  const [note,setNote] = useState('')
  const [price,setPrice] = useState('')
  const [busy,setBusy] = useState(false)
  const [error,setError] = useState('')
  const [confirmed,setConfirmed] = useState(false)
  const paise = /^\d{1,8}(\.\d{1,2})?$/.test(price)?Math.round(Number(price)*100):0
  const approve = action==='approve'

  async function save() {
    setBusy(true)
    setError('')
    try {
      await reviewVendorProduct(product,action,note,approve?paise:null)
      await client.invalidateQueries({queryKey:vendorQueryKey})
      close()
    } catch (problem) {
      setError(problem instanceof Error?problem.message:'Product review failed.')
      setBusy(false)
    }
  }

  return <VendorDialog title={productReviewActions[action]} close={close} busy={busy}>
    <form onSubmit={event=>{event.preventDefault();void save()}}>
      <label className="admin-field">Remarks {action==='start'?'(optional)':'(required)'}
        <textarea value={note} onChange={event=>setNote(event.target.value)} required={action!=='start'} maxLength={2000} disabled={busy} />
      </label>
      {approve && <>
        <label className="admin-field">Final marketplace price (INR)<input value={price} onChange={event=>setPrice(event.target.value)}
          inputMode="decimal" required disabled={busy} /></label>
        <label><input type="checkbox" checked={confirmed} onChange={event=>setConfirmed(event.target.checked)} required disabled={busy} />
          {' '}I reviewed the product details, media and final price.</label>
        <p>Approval records the review in Seller Central. Storefront publication is a separate step.</p>
      </>}
      {error&&<p className="admin-error" role="alert">{error}</p>}
      <div className="admin-vendor-actions">
        <button type="button" className="admin-button" onClick={close} disabled={busy}>Cancel</button>
        <button type="submit" className="admin-button primary" disabled={busy||(action!=='start'&&!note.trim())||
          (approve&&(!confirmed||paise<1||paise>2_147_483_647))}>{busy?'Saving…':productReviewActions[action]}</button>
      </div>
    </form>
  </VendorDialog>
}

function ProductMediaDialog({ product, item, close }: { product: string; item: ProductReviewMedia; close: () => void }) {
  const signed = useQuery({queryKey:[...vendorQueryKey,'signed-media',product,item.id],queryFn:()=>signVendorProductMedia(product,item.id),
    retry:false,gcTime:0,refetchOnWindowFocus:false})
  return <VendorDialog title={item.label} close={close} wide>
    <div className="admin-vendor-actions">
      {signed.data&&<a className="admin-button" href={signed.data.url} target="_blank" rel="noopener noreferrer"><ExternalLink /> Open full size</a>}
      <button type="button" className="admin-button" onClick={close}>Close</button>
    </div>
    {signed.isLoading&&<VendorLoading />}
    {signed.isError&&<p className="admin-error" role="alert">{signed.error.message}</p>}
    {signed.data && (signed.data.type.startsWith('video/')
      ? <video className="admin-vendor-video" controls preload="metadata" src={signed.data.url} />
      : <img src={signed.data.url} alt={item.label} referrerPolicy="no-referrer" />)}
  </VendorDialog>
}

export function ProductModeration({ product, status, mediaCount }: { product: string; status: string; mediaCount: number }) {
  const [action,setAction] = useState<ProductReviewAction|null>(null)
  const [preview,setPreview] = useState<ProductReviewMedia|null>(null)
  const media = useQuery({queryKey:[...vendorQueryKey,'media',product],queryFn:()=>vendorProductMedia(product),retry:false})
  const actions: ProductReviewAction[] = status==='submitted' ? ['start','corrections','reject'] :
    status==='under_review' ? ['approve','corrections','reject'] :
      status==='approved' ? ['deactivate','archive'] : ['inactive','rejected'].includes(status) ? ['archive'] : []
  const missingMedia = !media.data?.some(item=>item.type.startsWith('image/')) || media.data.length!==mediaCount

  return <>
    {actions.length>0 && <section className="admin-panel admin-vendor-panel"><header><h2>Product review</h2></header>
      {status==='under_review'&&missingMedia&&<p className="admin-notice">Approval requires an image and access to all submitted media in private storage.</p>}
      <div className="admin-vendor-actions">{actions.map(operation=><button type="button" className={`admin-button ${operation==='approve'?'primary':''}`}
        key={operation} onClick={()=>setAction(operation)} disabled={operation==='approve'&&missingMedia}>{productReviewActions[operation]}</button>)}</div>
    </section>}
    <section className="admin-panel admin-vendor-panel"><header><h2>Submitted media</h2></header>
      {media.isLoading&&<VendorLoading />}
      {media.isError&&<p className="admin-error" role="alert">{media.error.message}</p>}
      {media.data&&(media.data.length?<div className="admin-vendor-actions">{media.data.map(item=><button type="button" key={item.id}
        className="admin-button" onClick={()=>setPreview(item)}>{item.label}{item.primary?' · Primary':''}</button>)}</div>
        : <VendorEmpty>{mediaCount?'Submitted files are unavailable in authorised private storage.':'No media has been submitted.'}</VendorEmpty>)}
    </section>
    {action&&<ProductReviewDialog product={product} action={action} close={()=>setAction(null)} />}
    {preview&&<ProductMediaDialog product={product} item={preview} close={()=>setPreview(null)} />}
  </>
}

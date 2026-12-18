import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Link } from 'react-router-dom'
import { catalogueSourceKey, catalogueSources, type CatalogueSource } from '../../../services/catalogueSources'
import { catalogVendors } from '../../../services/catalogVendors'
import { vendorDatasets } from '../../../services/vendorDatasets'
import { vendorDate, vendorMoney } from './format'
import { VendorDialog, VendorStatusBadge } from './shared'

function SourceLinkDialog({ fixedProduct, fixedSubmission, suggestedSubmission, close }: {
  fixedProduct?: string; fixedSubmission?: string; suggestedSubmission?: string; close: () => void
}) {
  const client = useQueryClient()
  const [product, setProduct] = useState(fixedProduct ?? '')
  const [submission, setSubmission] = useState(fixedSubmission ?? suggestedSubmission ?? '')
  const [productSearch, setProductSearch] = useState('')
  const [submissionSearch, setSubmissionSearch] = useState('')
  const [media, setMedia] = useState<string[]>([])
  const [reason, setReason] = useState('')
  const products = useQuery({
    queryKey: [...catalogueSourceKey, 'products', productSearch], queryFn: () => catalogueSources.searchProducts(productSearch),
    enabled: !fixedProduct, retry: false,
  })
  const datasets = useQuery({
    queryKey: [...catalogueSourceKey, 'eligible-datasets', submissionSearch],
    queryFn: () => vendorDatasets.list({ q: submissionSearch, supplier: null, category: null, review_status: 'approved', stock: null, images: null, page_number: 1 }),
    enabled: !fixedSubmission, retry: false,
  })
  const source = useQuery({
    queryKey: [...catalogueSourceKey, 'options', submission], queryFn: () => catalogueSources.options(submission),
    enabled: Boolean(submission), retry: false,
  })
  const history = useQuery({
    queryKey: [...catalogueSourceKey, 'product', product], queryFn: () => catalogueSources.history({ product }),
    enabled: Boolean(product), retry: false, refetchOnWindowFocus: false,
  })
  const current = history.data?.find(item => !item.ended_at)
  const selected = media.filter(id => source.data?.media.some(item => item.id === id))
  const mutation = useMutation({
    mutationFn: () => catalogueSources.link({
      product, submission, approved_event: source.data!.event_id, selected_media: selected,
      expected_source: current?.id ?? null, ...(reason.trim() ? { reason: reason.trim() } : {}),
    }),
    onSuccess: async () => { await client.invalidateQueries({ queryKey: catalogueSourceKey }); close() },
  })
  const error = mutation.error ?? products.error ?? datasets.error ?? source.error ?? history.error
  return <VendorDialog title="Link approved catalogue source" close={close} busy={mutation.isPending} wide>
    <form onSubmit={event => { event.preventDefault(); if (source.data && history.data && selected.length) mutation.mutate() }}>
      {!fixedProduct && <>
        <label className="admin-field">Search catalogue products<input value={productSearch} maxLength={120} onChange={event => setProductSearch(event.target.value)} /></label>
        <label className="admin-field">Catalogue product<select required value={product} onChange={event => setProduct(event.target.value)}>
          <option value="">Select catalogue product</option>
          {products.data?.map(item => <option key={item.id} value={item.id}>{item.name} · {item.status} · {item.id.slice(0, 8)}</option>)}
        </select></label>
      </>}
      {!fixedSubmission && <>
        <label className="admin-field">Search approved datasets<input value={submissionSearch} maxLength={120} onChange={event => setSubmissionSearch(event.target.value)} /></label>
        <label className="admin-field">Approved dataset<select required value={submission} onChange={event => { setSubmission(event.target.value); setMedia([]) }}>
          <option value="">Select approved dataset</option>
          {submission && !datasets.data?.rows.some(item => item.id === submission) && <option value={submission}>{submission}</option>}
          {datasets.data?.rows.map(item => <option key={item.id} value={item.id}>{item.name} · {item.store_name} · {item.sku}</option>)}
        </select></label>
      </>}
      {submission && source.isPending && <p role="status">Checking approved dataset and originals…</p>}
      {source.data === null && <p>Approve a reviewed dataset with a recorded approval event before linking it.</p>}
      {source.data && <fieldset className="admin-dataset-corrections">
        <legend>Originals from approved version {source.data.event_id}</legend>
        {!source.data.media.length && <p>No authorized original files are available for this version.</p>}
        {source.data.media.map(item => <label className="admin-check" key={item.id}><input type="checkbox" checked={selected.includes(item.id)}
          onChange={event => setMedia(event.target.checked ? [...selected, item.id] : selected.filter(id => id !== item.id))} />
          {item.filename ?? item.label}</label>)}
      </fieldset>}
      {current && <label className="admin-field">Reason for replacing source from {current.vendor_name}
        <textarea value={reason} onChange={event => setReason(event.target.value)} required minLength={3} maxLength={2000} />
      </label>}
      {error && <p role="alert" className="admin-error">{error.message}</p>}
      <div className="admin-actions">
        <button className="admin-button" type="button" onClick={close}>Cancel</button>
        <button className="admin-button primary" type="submit" disabled={!product || !history.data || !selected.length ||
          (current && reason.trim().length < 3) || mutation.isPending}>
          {mutation.isPending ? 'Saving…' : 'Save source link'}
        </button>
      </div>
    </form>
  </VendorDialog>
}

function SourceDetails({ item, catalogue }: { item: CatalogueSource; catalogue: boolean }) {
  return <div className="admin-catalogue-source-record">
    <p>{catalogue ? <Link to={`/admin/vendors/products/${item.submission_id}`}>{item.submission_name || item.submission_id}</Link>
      : <Link to={`/admin/products/${item.product_id}/edit`}>{item.product_name}</Link>}
      {' · '}{item.vendor_name}{item.submission_sku ? ` · ${item.submission_sku}` : ''}</p>
    <p>Approved dataset version {item.dataset_event_id} · {vendorDate(item.approved_at)}</p>
    <p>Linked {vendorDate(item.linked_at)}{item.ended_at ? ` · Replaced ${vendorDate(item.ended_at)}` : ''}</p>
    {item.revision_reason && <p>Link reason: {item.revision_reason}</p>}
    <details><summary>Source references ({item.media_ids.length} originals)</summary>
      <p>Submission <code>{item.submission_id}</code></p>
      <ul>{item.media_ids.map(id => <li key={id}><code>{id}</code></li>)}</ul>
    </details>
    {!catalogue && !item.ended_at && <div className="admin-vendor-actions">
      <span>{item.current_assignment ? `${item.current_assignment.vendor_name} · ${item.current_assignment.confirmed_at ? 'Confirmed' : 'Awaiting confirmation'}` : 'Unassigned'}</span>
      <Link className="admin-button" to={`/admin/vendors/assignments?assign=${item.product_id}`}>Manage supplier assignment</Link>
    </div>}
  </div>
}

export function DatasetCatalogueLinks({ submissionId, status }: { submissionId: string; status: string }) {
  const [editing, setEditing] = useState(false)
  const links = useQuery({ queryKey: [...catalogueSourceKey, 'submission', submissionId], queryFn: () => catalogueSources.history({ submission: submissionId }), retry: false })
  const active = links.data?.filter(item => !item.ended_at) ?? []
  const past = links.data?.filter(item => item.ended_at) ?? []
  return <section className="admin-panel admin-vendor-panel">
    <header><h2>Linked Factory1800 products</h2><VendorStatusBadge status={status} /></header>
    {links.error && <p role="alert" className="admin-error">{links.error.message}</p>}
    {links.data && !active.length && <p>No current catalogue links.</p>}
    {active.map(item => <SourceDetails key={item.id} item={item} catalogue={false} />)}
    {past.length > 0 && <details><summary>Source-link history</summary>{past.map(item => <SourceDetails key={item.id} item={item} catalogue={false} />)}</details>}
    {status === 'approved' && <div className="admin-vendor-actions">
      <Link className="admin-button" to={`/admin/products/new?dataset=${submissionId}`}>Create catalogue product</Link>
      <button className="admin-button" type="button" onClick={() => setEditing(true)}>Link existing catalogue product</button>
    </div>}
    {editing && <SourceLinkDialog fixedSubmission={submissionId} close={() => setEditing(false)} />}
  </section>
}

export function CatalogueSourceAndSupplier({ productId, suggestedSubmission }: { productId: string; suggestedSubmission?: string }) {
  const [editing, setEditing] = useState(false)
  const links = useQuery({ queryKey: [...catalogueSourceKey, 'product', productId], queryFn: () => catalogueSources.history({ product: productId }), retry: false })
  const state = useQuery({ queryKey: ['admin', 'catalog-assignment-detail', [productId]], queryFn: () => catalogVendors.state([productId]), retry: false })
  const current = links.data?.find(item => !item.ended_at)
  const history = links.data?.filter(item => item.ended_at) ?? []
  const active = state.data?.find(item => !item.ended_at)
  return <section className="admin-editor-card">
    <header><h2>Source and supplier</h2></header>
    {(links.error || state.error) && <p role="alert" className="admin-error">{(links.error ?? state.error)?.message}</p>}
    {suggestedSubmission && <p>Source selected for review: <Link to={`/admin/vendors/products/${suggestedSubmission}`}>Open vendor dataset</Link></p>}
    {current && <SourceDetails item={current} catalogue />}
    {links.data && !current && <p>No dataset source linked.</p>}
    {history.length > 0 && <details><summary>Source-link history</summary>{history.map(item => <SourceDetails key={item.id} item={item} catalogue />)}</details>}
    <button type="button" className="admin-button" onClick={() => setEditing(true)}>{current ? 'Replace source link' : 'Link approved dataset'}</button>
    <h3>Supplier assignment</h3>
    {active && <p>{active.vendor_name} · {active.confirmed_at ? `Confirmed ${vendorDate(active.confirmed_at)}` : 'Awaiting confirmation'} ·
      {' '}{vendorMoney(active.supply_price_paise / 100, 'INR')} per unit · {active.preparation_days} preparation days</p>}
    {state.data && !active && <p>No active supplier assignment.</p>}
    {state.data && state.data.length > 0 && <details><summary>Assignment history</summary><ul>
      {state.data.map(item => <li key={item.id}>{item.vendor_name} · {vendorMoney(item.supply_price_paise / 100, 'INR')} per unit ·
        {' '}{item.preparation_days} days · {item.ended_at ? `Ended ${vendorDate(item.ended_at)}` : 'Active'}{item.end_reason ? ` · ${item.end_reason}` : ''}</li>)}
    </ul></details>}
    <Link className="admin-button" to={`/admin/vendors/assignments?assign=${productId}`}>Manage vendor assignment</Link>
    {editing && <SourceLinkDialog fixedProduct={productId} suggestedSubmission={suggestedSubmission} close={() => setEditing(false)} />}
  </section>
}

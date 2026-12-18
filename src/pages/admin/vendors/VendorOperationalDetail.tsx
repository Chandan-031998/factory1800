import { useEffect, useState, type ReactNode } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Link, useLocation, useParams } from 'react-router-dom'
import { adjustVendorInventory, vendorOperations, vendorQueryKey, type OperationalRow, type SupportThread } from '../../../services/vendorAdmin'
import { fulfilmentLabels, vendorDate, vendorMoney } from './format'
import { requireSupabase } from '../../../lib/supabase'
import { CatalogFulfilment } from './CatalogFulfilment'
import { ProductModeration } from './ProductModeration'
import { DatasetGallery } from './DatasetMedia'
import { DatasetCatalogueLinks } from './CatalogueSource'
import { correctionLabels, datasetKey, mediaStateText, vendorDatasets } from '../../../services/vendorDatasets'
import { VendorDialog, VendorEmpty, VendorHeading, VendorLoading, VendorRefresh, VendorStatusBadge, VendorTable } from './shared'

function Fields({ properties }: { properties: [string, ReactNode][] }) {
  return <dl className="admin-kv admin-vendor-breakable">
    {properties.map(([label,value])=><div key={label} style={{display:'contents'}}><dt>{label}</dt><dd>{value??'—'}</dd></div>)}
  </dl>
}

function Details({ title, headings, fields, records }: {
  title: string; headings: string[]; fields: string[]; records: OperationalRow[]
}) {
  return <section className="admin-panel admin-vendor-panel">
    <header><h2>{title}</h2></header>
    {records.length ? <VendorTable columns={headings}>{records.map(row=><tr key={row.id}>
      {fields.map(key=><td key={key}>{row[key] === true ? 'Yes' : row[key] === false ? 'No'
        : key==='created_at' ? vendorDate(String(row[key]??'')||null) : row[key]??'—'}</td>)}
    </tr>)}</VendorTable> : <VendorEmpty>No {title.toLowerCase()} recorded.</VendorEmpty>}
  </section>
}

function DetailStatus({ loading, error }: { loading: boolean; error: Error | null }) {
  if (loading) return <VendorLoading />
  return error && <p className="admin-error" role="alert">{error.message}</p>
}

function StockAdjustment({ id, close }: { id:string; close:()=>void }) {
  const client = useQueryClient()
  const [change,setChange] = useState('')
  const [reason,setReason] = useState('')
  const [busy,setBusy] = useState(false)
  const [error,setError] = useState('')
  const delta = Number(change)
  const valid = Number.isInteger(delta)&&delta!==0&&delta>=-2147483648&&delta<=2147483647

  async function save() {
    setBusy(true)
    setError('')
    try {
      await adjustVendorInventory(id,delta,reason)
      await client.invalidateQueries({queryKey:vendorQueryKey})
      close()
    } catch(problem) {
      setError(problem instanceof Error?problem.message:'Stock adjustment failed.')
      setBusy(false)
    }
  }

  return <VendorDialog title="Adjust vendor product stock" close={close} busy={busy}>
    <form onSubmit={event=>{event.preventDefault();void save()}}>
      <label className="admin-field">Quantity change<input type="number" value={change} step="1" required disabled={busy}
        onChange={event=>setChange(event.target.value)} /><small>Enter a negative number to decrease available stock.</small></label>
      <label className="admin-field">Reason<textarea value={reason} maxLength={2000} required disabled={busy}
        onChange={event=>setReason(event.target.value)} /></label>
      {error&&<p className="admin-error" role="alert">{error}</p>}
      <div className="admin-vendor-actions">
        <button type="button" className="admin-button" onClick={close} disabled={busy}>Cancel</button>
        <button type="submit" className="admin-button primary" disabled={busy||!valid||!reason.trim()}>{busy?'Saving…':'Record adjustment'}</button>
      </div>
    </form>
  </VendorDialog>
}

function specification(value: unknown): string {
  if (value === null || value === undefined || value === '') return '—'
  if (Array.isArray(value)) return value.map(specification).join(', ') || '—'
  if (typeof value === 'object') return Object.entries(value).map(([key, item]) =>
    `${key.replaceAll('_', ' ')}: ${specification(item)}`).join(' · ') || '—'
  return String(value)
}

export function VendorProductDetail() {
  const { id = '' } = useParams()
  const { hash } = useLocation()
  const [adjust, setAdjust] = useState(false)
  const query = useQuery({ queryKey: [...datasetKey, 'detail', id], queryFn: () => vendorDatasets.detail(id), retry: false })
  const gallery = useQuery({ queryKey: [...datasetKey, 'gallery', id], queryFn: () => vendorDatasets.gallery(id), retry: false })
  const data = query.data
  const product = data?.product
  const ready = gallery.data?.some(item => item.available && item.type?.startsWith('image/')) === true
    && gallery.data.every(item => item.available) && gallery.data.length === data?.media_count

  useEffect(() => {
    if (hash === '#dataset-review' && product) document.getElementById('dataset-review')?.scrollIntoView()
  }, [hash, product])

  return <>
    <VendorHeading title={String(product?.name ?? 'Vendor product dataset')}>
      <div className="admin-actions"><Link className="admin-button" to="/admin/vendors/products">Vendor Products</Link>
        {product && product.approval_status !== 'archived' && <button className="admin-button" type="button" onClick={() => setAdjust(true)}>Adjust stock</button>}
        <VendorRefresh refresh={() => { void query.refetch(); void gallery.refetch() }} fetching={query.isFetching || gallery.isFetching} />
      </div>
    </VendorHeading>
    <DetailStatus loading={query.isPending} error={query.error} />
    {adjust && <StockAdjustment id={id} close={() => setAdjust(false)} />}
    {data && product && <>
      <section className="admin-panel admin-vendor-panel">
        <header><h2>Submission details</h2><VendorStatusBadge status={String(product.approval_status)} /></header>
        <Fields properties={[
          ['Vendor', <Link className="admin-vendor-table-link" to={`/admin/vendors/${product.vendor_id}`}>{product.store_name}</Link>],
          ['SKU', product.sku], ['Brand', product.brand],
          ['Category', data.parent_category ?? product.category_name],
          ...(data.parent_category ? [['Subcategory', product.category_name] as [string, ReactNode]] : []),
          ['Short description', product.short_description], ['Description', product.description],
          ['Unit supply price', typeof product.vendor_price === 'number' ? vendorMoney(product.vendor_price, 'INR') : product.vendor_price],
          ['Suggested price', typeof product.suggested_price === 'number' ? vendorMoney(product.suggested_price, 'INR') : product.suggested_price],
          ['Available stock', product.available_quantity],
          ['Submitted', vendorDate(typeof product.submitted_at === 'string' ? product.submitted_at : null)],
          ['Last updated', vendorDate(typeof product.updated_at === 'string' ? product.updated_at : null)],
          ...(product.preparation_days != null ? [['Preparation time', `${product.preparation_days} days`] as [string, ReactNode]] : []),
          ['Latest review note', product.approval_notes],
          ...(typeof product.marketplace_price_paise === 'number' ? [
            ['Historical marketplace price', vendorMoney(product.marketplace_price_paise / 100, 'INR')] as [string, ReactNode],
          ] : []),
        ]} />
      </section>
      <div id="dataset-review">
        <ProductModeration product={id} updatedAt={String(product.updated_at ?? '')} status={String(product.approval_status)} ready={ready} />
      </div>
      <DetailStatus loading={gallery.isPending} error={gallery.error} />
      {gallery.data && <DatasetGallery detail={data} gallery={gallery.data} emptyMessage={mediaStateText[data.media_state]} />}
      <section className="admin-panel admin-vendor-panel">
        <header><h2>Product specifications</h2></header>
        {data.attributes.length ? <Fields properties={data.attributes.map(attribute => [
          attribute.label, [specification(attribute.value), attribute.unit].filter(Boolean).join(' '),
        ])} /> : <VendorEmpty>No recorded product specifications.</VendorEmpty>}
      </section>
      <section className="admin-panel admin-vendor-panel">
        <header><h2>Variants</h2></header>
        {data.variants.length ? <VendorTable columns={['SKU', 'Options', 'Stock', 'Unit supply price', 'Suggested price', 'Weight', 'Active']}>
          {data.variants.map(variant => <tr key={variant.id}>
            <td>{variant.sku}</td><td>{specification(variant.attribute_values)}</td><td>{variant.available_quantity}</td>
            <td>{typeof variant.vendor_price === 'number' ? vendorMoney(variant.vendor_price, 'INR') : variant.vendor_price ?? '—'}</td>
            <td>{typeof variant.suggested_price === 'number' ? vendorMoney(variant.suggested_price, 'INR') : variant.suggested_price ?? '—'}</td>
            <td>{variant.weight ?? '—'}</td><td>{variant.is_active ? 'Yes' : 'No'}</td>
          </tr>)}
        </VendorTable> : <VendorEmpty>No variants recorded.</VendorEmpty>}
      </section>
      <section className="admin-panel admin-vendor-panel">
        <header><h2>Review and resubmission history</h2></header>
        {data.history.length ? <VendorTable columns={['Event', 'Status', 'Topics and reason', 'Actor ID', 'Recorded']}>
          {data.history.map(event => <tr key={event.id}>
            <td>{event.event.replaceAll('_', ' ')}</td>
            <td>{[event.from_status, event.to_status].filter(Boolean).join(' → ').replaceAll('_', ' ')}</td>
            <td className="admin-vendor-breakable">{event.correction_topics.map(topic => correctionLabels[topic]).join(', ')}
              {event.note && <div>{event.note}</div>}</td>
            <td className="admin-vendor-breakable">{event.actor_id ?? '—'}</td><td>{vendorDate(event.occurred_at)}</td>
          </tr>)}
        </VendorTable> : <VendorEmpty>No dataset history recorded.</VendorEmpty>}
      </section>
      <DatasetCatalogueLinks submissionId={id} status={String(product.approval_status)} />
      <Details title="Stock movements" headings={['Recorded', 'Quantity change', 'Reason', 'Variant']}
        fields={['created_at', 'quantity_delta', 'reason', 'variant_id']} records={data.stock_history} />
    </>}
  </>
}

export function VendorOrderDetail() {
  const { id='' } = useParams()
  const query = useQuery({queryKey:[...vendorQueryKey,'order',id],queryFn:()=>vendorOperations.order(id),retry:false})
  const data = query.data
  return <>
    <VendorHeading title={String(data?.order.order_number??'Vendor order')}>
      <div className="admin-actions"><Link className="admin-button" to="/admin/vendors/orders">Vendor Orders</Link>
        <VendorRefresh refresh={()=>void query.refetch()} fetching={query.isFetching} /></div>
    </VendorHeading>
    <DetailStatus loading={query.isLoading} error={query.error} />
    {data && <>
      <section className="admin-panel admin-vendor-panel"><header><h2>Order summary</h2><VendorStatusBadge status={fulfilmentLabels[String(data.order.status)]??String(data.order.status)} /></header>
        <Fields properties={[
          ['Vendor',<Link className="admin-vendor-table-link" to={`/admin/vendors/${data.order.vendor_id}`}>{data.order.store_name}</Link>],
          ['Source order',data.order.source_order_reference],['Ordered',vendorDate(String(data.order.created_at))],
          ['Payment',<VendorStatusBadge status={String(data.order.payment_status)} />],
          ['Vendor earnings',typeof data.order.vendor_earnings==='number'&&data.order.currency?vendorMoney(data.order.vendor_earnings,data.order.currency):'—'],
        ]} />
      </section>
      <CatalogFulfilment id={id} status={String(data.order.status)} refresh={query.refetch}/>
      <VendorInvoiceIdentity vendorId={String(data.order.vendor_id)}/>
      <Details title="Order items" headings={['Product','Variant','Quantity','Unit price','Status']}
        fields={['product_name','variant_description','quantity','unit_price','status']} records={data.items} />
      <Details title="Shipments" headings={['Fulfilment','Carrier','Tracking','Status']}
        fields={['fulfilment_type','provider_code','awb_number','status']} records={data.shipments} />
      <Details title="Status history" headings={['Recorded','Previous status','Status','Note']}
        fields={['created_at','from_status','to_status','note']} records={data.history} />
    </>}
  </>
}

function VendorInvoiceIdentity({ vendorId }: { vendorId: string }) {
  const client = useQueryClient()
  const key = ['vendor-invoice-gstin',vendorId]
  const gstin = useQuery({ queryKey:key, retry:false, queryFn:async () => {
    const { data,error } = await requireSupabase().rpc('vendor_invoice_gstin',{ target:vendorId })
    if (error) throw error
    return data
  } })
  const save = useMutation({ mutationFn:async (value:string) => {
    const { data,error } = await requireSupabase().rpc('vendor_invoice_gstin',{ target:vendorId,registered_gstin:value })
    if (error) throw error
    return data
  }, onSuccess:value => {
    client.setQueryData(key,value)
    void client.invalidateQueries({ queryKey:['order-sellers'] })
  } })
  if (!gstin.isSuccess) return gstin.isError ? <p role="alert">Vendor invoice settings are unavailable.</p> : null
  return <section className="admin-panel admin-vendor-panel"><header><h2>Seller invoice registration</h2></header>
    <form key={gstin.data ?? ''} onSubmit={event => {
      event.preventDefault()
      save.mutate(String(new FormData(event.currentTarget).get('gstin') ?? ''))
    }}>
      <label className="admin-field">Verified seller GSTIN
        <input name="gstin" defaultValue={gstin.data ?? ''} maxLength={15} autoComplete="off" />
        <small>Enter the vendor’s verified GSTIN when applicable. Customers can view it on orders linked to this seller.</small>
      </label>
      <button className="admin-button primary" disabled={save.isPending}>Save seller GSTIN</button>
      {save.error && <p role="alert">{save.error.message}</p>}
      {save.isSuccess && <p role="status">Seller GSTIN saved.</p>}
    </form>
  </section>
}

function SupportForm({ ticket }: { ticket: SupportThread['ticket'] }) {
  const client = useQueryClient()
  const [reply,setReply] = useState('')
  const [priority,setPriority] = useState(ticket.priority)
  const [status,setStatus] = useState(ticket.status)
  const [saving,setSaving] = useState(false)
  const [error,setError] = useState('')
  const [saved,setSaved] = useState(false)

  async function save() {
    setSaving(true)
    setError('')
    setSaved(false)
    try {
      await vendorOperations.updateSupport(ticket.id,reply,priority,status)
      setReply('')
      setSaved(true)
      await client.invalidateQueries({queryKey:vendorQueryKey})
    } catch (problem) {
      setError(problem instanceof Error?problem.message:'Support update failed.')
    } finally {
      setSaving(false)
    }
  }

  return <section className="admin-panel admin-vendor-panel"><header><h2>Respond to vendor</h2></header>
    <form className="admin-form" onSubmit={event=>{event.preventDefault();void save()}}>
      <label className="admin-field">Priority<select value={priority} onChange={event=>setPriority(event.target.value)} disabled={saving}>
        {['low','normal','high','urgent'].map(value=><option key={value} value={value}>{value}</option>)}
      </select></label>
      <label className="admin-field">Status<select value={status} onChange={event=>setStatus(event.target.value)} disabled={saving}>
        {['open','in_progress','resolved','closed'].map(value=><option key={value} value={value}>{value.replaceAll('_',' ')}</option>)}
      </select></label>
      <label className="admin-field full">Reply<textarea value={reply} onChange={event=>setReply(event.target.value)} disabled={saving} maxLength={4000} rows={4} /></label>
      {error && <p className="admin-error full" role="alert">{error}</p>}
      {saved && <p className="full" role="status">Support ticket updated.</p>}
      <div className="admin-actions full"><button type="submit" className="admin-button primary"
        disabled={saving||(!reply.trim()&&priority===ticket.priority&&status===ticket.status)}>{saving?'Saving…':'Save support update'}</button></div>
    </form>
  </section>
}

export function VendorSupportDetail() {
  const { id='' } = useParams()
  const query = useQuery({queryKey:[...vendorQueryKey,'support',id],queryFn:()=>vendorOperations.thread(id),retry:false})
  const data = query.data
  return <>
    <VendorHeading title={data?.ticket.subject??'Support ticket'}>
      <div className="admin-actions"><Link className="admin-button" to="/admin/vendors/support">Vendor Support</Link>
        <VendorRefresh refresh={()=>void query.refetch()} fetching={query.isFetching} /></div>
    </VendorHeading>
    <DetailStatus loading={query.isLoading} error={query.error} />
    {data && <>
      <section className="admin-panel admin-vendor-panel"><header><h2>Conversation</h2><VendorStatusBadge status={data.ticket.status} /></header>
        <Fields properties={[
          ['Vendor',<Link className="admin-vendor-table-link" to={`/admin/vendors/${data.ticket.vendor_id}`}>{data.ticket.store_name}</Link>],
          ['Category',data.ticket.category],['Priority',data.ticket.priority],['Opened',vendorDate(String(data.ticket.created_at))],
          ['Description',data.ticket.description],
        ]} />
        {data.messages.length>0 && <VendorTable columns={['Author','Date','Message','Attachment']}>{data.messages.map(message=><tr key={message.id}>
          <td>{message.author_id}</td><td>{vendorDate(message.created_at)}</td><td className="admin-vendor-breakable">{message.body}</td>
          <td>{message.has_attachment?'File on record':'—'}</td></tr>)}</VendorTable>}
      </section>
      <SupportForm key={data.ticket.id} ticket={data.ticket} />
    </>}
  </>
}

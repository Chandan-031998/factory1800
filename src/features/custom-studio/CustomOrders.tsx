import { useState, type ReactNode } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Link, useParams } from 'react-router-dom'
import { FileText, Package } from 'lucide-react'
import { Button } from '../../components/common/Button'
import { useAuth } from '../../context/AuthContext'
import { usePageMeta } from '../../hooks/usePageMeta'
import { formatPrice } from '../../lib/format'
import type { Json } from '../../types/database.types'
import { cancelStudioRequest, listStudioRequests, loadStudioRequest, studioAttachmentUrl, studioOrdersKey,
  useStudioConfiguration, type StudioAttachment } from './api'
import { studioFieldDisplayValue, studioPath } from './config'
import { isStudioId } from './draft'
import { customerCanCancel, managementKey, statusLabel, studioManagement } from '../studio-management/api'
import { QuotePanel } from '../studio-management/QuotePanel'
import { DesignPanel } from '../studio-management/DesignPanel'
import { Conversation } from '../studio-management/Conversation'
import { ErrorText } from '../studio-management/shared'
import { manufacturing, manufacturingKey } from '../studio-manufacturing/api'
import { ShipmentTracking } from '../studio-manufacturing/ProductionDesk'
import { stageName } from '../studio-manufacturing/format'
import '../studio-management/management.css'
import { commerceKey, studioCommerce } from '../studio-commerce/api'
import { OrderCommerce } from '../studio-commerce/OrderCommerce'
import './studio.css'

const ordersPath = '/account?tab=custom-orders'
const dateFormat = new Intl.DateTimeFormat('en-IN', { dateStyle: 'medium', timeZone: 'Asia/Kolkata' })
const dateLabel = (value: string | null) => value ? dateFormat.format(new Date(value)) : undefined
const detailPath = (id: string) => `/account/custom-orders/${id}`

function AttachmentPreview({ attachment, customer }: { attachment: StudioAttachment; customer: string }) {
  const preview = useQuery({
    queryKey: [...studioOrdersKey, 'attachment', customer, attachment.id],
    queryFn: () => studioAttachmentUrl(attachment),
    staleTime: 45_000,
    gcTime: 60_000,
    retry: false,
  })
  return preview.data ? <img className="studio-order-reference" src={preview.data} alt="Reference image"
    loading="lazy" referrerPolicy="no-referrer" /> : <FileText className="studio-reference-placeholder" aria-label="Reference image unavailable" />
}

function DownloadReference({ attachment }: { attachment: StudioAttachment }) {
  const download = useMutation({
    mutationFn: () => studioAttachmentUrl(attachment, true),
    onSuccess: (url) => {
      const link = document.createElement('a')
      link.href = url
      link.rel = 'noopener noreferrer'
      link.click()
    },
  })
  return <li>
    <button className="text-link" type="button" disabled={download.isPending} onClick={() => download.mutate()}>
      {download.isPending ? 'Preparing download…' : attachment.filename}
    </button>
    {download.isError && <small role="alert">This file could not be opened. Try again.</small>}
  </li>
}

export function CustomOrdersPanel({ customer }: { customer: string }) {
  const [page, setPage] = useState(0)
  const requests = useQuery({ queryKey: [...studioOrdersKey, customer, page], queryFn: () => listStudioRequests(customer, page * 20) })
  const configuration = useStudioConfiguration()
  const metrics=useQuery({queryKey:[...commerceKey,'metrics',customer],queryFn:studioCommerce.metrics,retry:false})
  if (requests.isPending) return <p role="status">Loading your custom requests…</p>
  if (requests.isError) return <p role="alert">We couldn’t load your custom requests. <button className="text-link" type="button" onClick={() => void requests.refetch()}>Retry</button></p>
  return <>
    {metrics.data?.requests!=null&&<dl className="studio-account-metrics">{([
      ['Total requests',metrics.data.requests],['Pending quotations',metrics.data.quotations],['Pending design approvals',metrics.data.designs],
      ['Awaiting payment',metrics.data.payment],['Active orders',metrics.data.active],['Completed orders',metrics.data.completed],
    ] as const).map(([label,value])=><div key={label}><dt>{label}</dt><dd>{value}</dd></div>)}</dl>}
    {requests.data.length === 0 && <div className="empty-state">
      <Package /><h3>{page ? 'No more custom requests' : 'No custom requests yet'}</h3>
      {!page && <Button to={studioPath}>Visit Custom Studio</Button>}
    </div>}
    <div className="account-list studio-order-list">{requests.data.map((request) => {
      const image = request.customisation_attachments?.find((item) => !item.cleanup_pending && item.mime_type.startsWith('image/'))
      const draftCategory = configuration.data?.categories.find(({ id }) => id === request.draft.categoryId)?.label
      return <article key={request.id}>
        {image && <AttachmentPreview attachment={image} customer={customer} />}
        <div><strong>{request.product_name || request.draft.productName || 'Custom design'}</strong>
          <span>{request.category_label ?? draftCategory ?? 'Custom Studio'}</span></div>
        <span>{request.reference ?? 'Draft'}{request.submitted_at && <> · {dateLabel(request.submitted_at)}</>}</span>
        <span>{statusLabel(request.status)}</span>
        <Link className="text-link" to={detailPath(request.id)}>View details</Link>
      </article>
    })}</div>
    {(page > 0 || requests.data.length === 20) && <div className="studio-actions">
      <Button variant="outline" type="button" disabled={page === 0} onClick={() => setPage(page - 1)}>Previous</Button>
      <Button variant="outline" type="button" disabled={requests.data.length < 20} onClick={() => setPage(page + 1)}>Next</Button>
    </div>}
  </>
}

function displayValue(value: Json): ReactNode {
  if (value == null) return null
  if (typeof value === 'boolean') return value ? 'Yes' : 'No'
  if (Array.isArray(value)) {
    return value.map((item) => typeof item === 'object' && item && !Array.isArray(item) ? item.filename : item).join(', ')
  }
  return typeof value === 'object' ? JSON.stringify(value) : String(value)
}

function Details({ title, rows }: { title: string; rows: [string, ReactNode][] }) {
  const filled = rows.filter(([, value]) => value != null && value !== '')
  return filled.length > 0 && <section className="studio-review__section">
    <h2>{title}</h2>
    <dl>{filled.map(([label, value], index) => <div key={`${label}-${index}`}><dt>{label}</dt><dd>{value}</dd></div>)}</dl>
  </section>
}

export function CustomOrderDetail() {
  const { id = '' } = useParams()
  const { user } = useAuth()
  const queryClient = useQueryClient()
  const customer = user?.id ?? ''
  const [confirmCancel, setConfirmCancel] = useState(false)
  const detail = useQuery({
    queryKey: [...studioOrdersKey, 'detail', customer, id],
    queryFn: () => loadStudioRequest(id, customer),
    enabled: Boolean(customer && isStudioId(id)),
    retry: false,
  })
  const configuration = useStudioConfiguration()
  const workflow = useQuery({
    queryKey: [...managementKey, 'customer', customer, id],
    queryFn: () => studioManagement.workflow(id),
    enabled: Boolean(customer && isStudioId(id) && detail.data?.submitted_at),
    retry: false,
  })
  const shipping = useQuery({ queryKey: [...manufacturingKey,'shipping',customer,id],
    queryFn: () => manufacturing.shipping(id),
    enabled: Boolean(customer && detail.data?.submitted_at && ['confirmed','in_production','completed'].includes(detail.data.status)),
    retry: false })
  const commerce=useQuery({queryKey:[...commerceKey,'customer',customer,id],queryFn:()=>studioCommerce.detail(id),
    enabled:Boolean(customer&&detail.data?.submitted_at),retry:false})
  async function refreshWorkflow() {
    await Promise.all([
      queryClient.invalidateQueries({ queryKey: studioOrdersKey }),
      queryClient.invalidateQueries({ queryKey: managementKey }),
      queryClient.invalidateQueries({ queryKey: manufacturingKey }),
      queryClient.invalidateQueries({ queryKey: commerceKey }),
    ])
  }
  const cancel = useMutation({
    mutationFn: () => cancelStudioRequest(id),
    onSuccess: async () => {
      setConfirmCancel(false)
      await refreshWorkflow()
    },
  })
  usePageMeta('Custom order details', 'View your Factory1800 Custom Studio request.', { noindex: true })
  if (isStudioId(id) && detail.isPending) return <div className="shell studio-status" role="status">Loading your request…</div>
  if (!detail.data) return <div className="shell studio-status"><h1>Request unavailable</h1><Button to={ordersPath}>My Custom Orders</Button></div>
  const request = detail.data
  const category = configuration.data?.categories.find(({ id }) => id === request.draft.categoryId)
  const measurement = request.customer_measurements
  const attachments = request.customisation_attachments?.filter(({ cleanup_pending }) => !cleanup_pending) ?? []
  const image = attachments.find((attachment) => attachment.mime_type.startsWith('image/'))
  return <article className="shell studio-wizard studio-order-detail">
    <Link className="studio-backlink" to={ordersPath}>My Custom Orders</Link>
    <header className="studio-order-heading">
      <h1>{request.product_name || request.draft.productName || 'Custom design'}</h1>
      <p>{request.reference ?? 'Draft'} · {statusLabel(request.status)}{request.submitted_at && <> · {dateLabel(request.submitted_at)}</>}</p>
      {commerce.data?.order_reference && <p>Custom order {commerce.data.order_reference}</p>}
    </header>
    {commerce.data?.product_image ? <img className="studio-order-reference" src={studioCommerce.image(commerce.data.product_image)}
      alt={request.product_name??'Catalogue product'} loading="lazy"/> : image && <AttachmentPreview attachment={image} customer={customer} />}
    <div className="studio-review">
      <Details title="Product" rows={[
        ['Category', request.category_label ?? category?.label], ['Subcategory', request.subcategory ?? request.draft.subcategory],
        ['Customisation type', (request.customisation_type ?? request.draft.type) === 'existing' ? 'Existing product' : 'Original design'],
        ['Quantity', request.quantity ?? request.draft.quantity], ['Occasion', request.design_specifications.occasion ?? request.draft.occasion],
      ]} />
      {request.design_specifications.amendment && <Details title="Authorised specification update" rows={[["Amendment",request.design_specifications.amendment]]}/>}
      <Details title="Design preferences" rows={request.status === 'draft'
        ? Object.entries(request.draft.design ?? {}).map(([key, value]) => {
          const field = category?.fields.find((item) => item.id === key)
          return [field?.label ?? key, displayValue(studioFieldDisplayValue(field ?? { id: key }, value))]
        })
        : request.customisation_responses.filter(({ section }) => section === 'design')
          .map(({ definition, value }) => [definition.label, displayValue(studioFieldDisplayValue(definition, value))])} />
      <Details title="Measurements" rows={[
        ['Sizing method', measurement?.sizing_method ?? request.draft.measurementMode],
        ['Standard size', measurement?.standard_size ?? request.draft.standardSize], ['Unit', measurement?.unit],
        ...request.customisation_responses.filter(({ section }) => section === 'measurements')
          .map(({ definition, value }): [string, ReactNode] => [definition.label, displayValue(value)]),
        ['Additional measurements', displayValue(measurement?.measurements.additional ?? null)],
      ]} />
      <Details title="Budget and delivery" rows={[
        ['Minimum budget', request.min_budget_paise == null ? request.draft.minBudget : formatPrice(request.min_budget_paise / 100)],
        ['Maximum budget', request.max_budget_paise == null ? request.draft.maxBudget : formatPrice(request.max_budget_paise / 100)],
        ['Required delivery date', dateLabel(request.delivery_date ?? request.draft.deliveryDate ?? null)],
        ['Occasion date', dateLabel(request.occasion_date ?? request.draft.occasionDate ?? null)],
        ['Delivery PIN code', request.delivery_pin ?? request.draft.pin], ['Instructions', request.instructions ?? request.draft.instructions],
        ['Name', request.contact_name ?? request.draft.name], ['Email', request.contact_email ?? request.draft.email],
        ['Phone', request.contact_phone ?? request.draft.phone], ['Reference notes', request.design_specifications.references ?? request.draft.referenceDescription],
      ]} />
      {attachments.length > 0 && <section className="studio-review__section"><h2>Reference files</h2>
        <ul>{attachments.map((attachment) => <DownloadReference key={attachment.id} attachment={attachment} />)}</ul>
      </section>}
      {shipping.data?.stage && <section className="studio-review__section">
        <h2>Production and delivery</h2>
        <p>{stageName(shipping.data.stage)}{shipping.data.planned_delivery_date && <> · Expected {dateLabel(shipping.data.planned_delivery_date)}</>}</p>
        {shipping.data.shipment && <ShipmentTracking shipment={shipping.data.shipment}/>}
        {request.reference && <Link className="text-link" to={`/track-order?number=${encodeURIComponent(commerce.data?.order_reference??request.reference)}`}>Track this order</Link>}
      </section>}
      <Details title="Status history" rows={[...request.customisation_status_history]
        .sort((a, b) => a.created_at.localeCompare(b.created_at))
        .map((event) => [statusLabel(event.status), dateLabel(event.created_at)])} />
    </div>
    {workflow.data && Array.isArray(workflow.data.quotes) && <div className="studio-customer-workflow">
      <QuotePanel id={request.id} status={request.status} quotes={workflow.data.quotes} admin={false} refresh={refreshWorkflow}/>
      <DesignPanel request={request.id} status={request.status} designs={workflow.data.designs} admin={false} refresh={refreshWorkflow}/>
      <Conversation request={request.id} status={request.status} messages={workflow.data.messages} refresh={refreshWorkflow}/>
    </div>}
    {commerce.data?.status && <div className="studio-customer-workflow"><OrderCommerce id={id} data={commerce.data} refresh={refreshWorkflow}/></div>}
    <ErrorText error={workflow.error}/>
    <div className="studio-actions">
      {request.status === 'draft' && <Button to={`${studioPath}/request?draft=${id}`}>Edit draft</Button>}
      {customerCanCancel(request.status) && !confirmCancel &&
        <Button type="button" variant="outline" onClick={() => setConfirmCancel(true)}>Cancel request</Button>}
      {confirmCancel && <><p>Cancel this request?</p>
        <Button type="button" variant="outline" onClick={() => setConfirmCancel(false)} disabled={cancel.isPending}>Keep request</Button>
        <Button type="button" onClick={() => cancel.mutate()} disabled={cancel.isPending}>Confirm cancellation</Button>
      </>}
    </div>
    {cancel.isError && <p role="alert">{cancel.error.message}</p>}
  </article>
}

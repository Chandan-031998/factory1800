import { newRequestId } from '../../lib/requestId'
import { useEffect, useRef, useState, type FormEvent } from 'react'
import { Link, useLocation, useNavigate, useSearchParams } from 'react-router-dom'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { ArrowLeft, ArrowRight } from 'lucide-react'
import { Button } from '../../components/common/Button'
import { useAuth } from '../../context/AuthContext'
import { useProduct } from '../../hooks/useCatalog'
import { usePageMeta } from '../../hooks/usePageMeta'
import { formatPrice } from '../../lib/format'
import { fieldValue, selectOptions, requestTypes, studioPath, visibleFields, type RequestType, type StudioConfiguration } from './config'
import { clearStudioDraft, isStudioId, readStudioDraft, restoreStudioDraft, saveStudioDraft, steps, validateStep,
  type ReferenceAttachment, type StepErrors, type StepId, type StudioDraft } from './draft'
import { DynamicField, StudioFileInput, StudioInput, StudioSelect } from './Fields'
import { OriginalProduct, ProductPicker } from './ProductSelection'
import { AttachmentList, ReferenceUploader } from './References'
import { commerceKey, studioCommerce } from '../studio-commerce/api'
import { collectReferenceFiles, referenceFileAccept } from './files'
import { Delivery, Measurements, ProductName, Quantity, Review } from './WizardSections'
import { StudioSignIn } from './StudioSignIn'
import { loadStudioRequest, removeStudioAttachment, saveStudioRequest, studioOrdersKey, submitStudioRequest, uploadStudioAttachment,
  useStudioConfiguration, type StudioAttachment, type StudioRequestDetail } from './api'
import './studio.css'

export default function StudioWizard({ mode = '' }: { mode?: RequestType | '' }) {
  const [search] = useSearchParams()
  const { user, loading } = useAuth()
  const location = useLocation()
  const resume = search.get('draft')
  const slug = mode === 'existing' ? search.get('product') || undefined : undefined
  const variantId = search.get('variant') ?? ''
  const prefill = useProduct(slug)
  const configuration = useStudioConfiguration(prefill.data?.id)
  const existing = useQuery({
    queryKey: [...studioOrdersKey, 'detail', user?.id, resume],
    queryFn: () => loadStudioRequest(resume!, user!.id),
    enabled: isStudioId(resume) && Boolean(user),
    retry: false,
  })
  const category = configuration.data?.categories.find(({ id }) => id === (prefill.data ? configuration.data?.productCategory : search.get('category')))
  usePageMeta('Customisation request', 'Prepare your Factory1800 Custom Studio design brief.', { noindex: true })

  if (resume && (!isStudioId(resume) || (!loading && !user))) return <div className="shell studio-status">
    <h1>Open your draft</h1><p>Sign in to your account to continue a saved Custom Studio draft.</p>
    <Link className="button button--primary" to="/login" state={{ from: location.pathname + location.search }}>Sign in</Link>
  </div>
  if (configuration.isPending || (slug && prefill.isPending) || (resume && (loading || existing.isPending))) {
    return <div className="shell studio-status" role="status"><h1>Custom Studio</h1><p>Loading your customisation form…</p></div>
  }
  if (configuration.isError || existing.isError || (slug && (prefill.isError || !category))) return <div className="shell studio-status">
    <h1>We couldn’t open this request</h1>
    <p>Try loading the form again or start a new request.</p>
    <div className="studio-actions">
      <Button type="button" variant="outline" onClick={() => {
        if (configuration.isError) void configuration.refetch()
        if (prefill.isError) void prefill.refetch()
        if (existing.isError) void existing.refetch()
      }}>Retry</Button>
      <Button to={studioPath}>Custom Studio</Button>
    </div>
  </div>
  if (!configuration.data?.enabled || !configuration.data.categories.length) return <div className="shell studio-status">
    <h1>Custom Studio</h1><p>Requests are currently unavailable.</p>
  </div>
  if (existing.data && existing.data.status !== 'draft') return <div className="shell studio-status">
    <h1>This request is no longer a draft</h1><Button to="/account?tab=custom-orders">My Custom Orders</Button>
  </div>

  const scope = JSON.stringify([mode, slug ?? '', category?.id ?? '', variantId, resume ?? ''])
  return <Wizard key={scope} scope={scope} configuration={configuration.data} existing={existing.data}
    returnTo={location.pathname + location.search} defaults={{
      type: mode,
      categoryId: category?.id ?? '',
      subcategory: prefill.data?.subcategory ?? '',
      productSlug: prefill.data?.slug ?? '',
      variantId,
    }} />
}

function Wizard({ scope, defaults, configuration, existing, returnTo }: {
  scope: string; defaults: Partial<StudioDraft>; configuration: StudioConfiguration; existing?: StudioRequestDetail; returnTo: string
}) {
  const [initial] = useState(() => readStudioDraft(scope, defaults))
  const [draft, setDraft] = useState(() => existing ? restoreStudioDraft(existing.draft) : initial.draft)
  const [requestId] = useState(() => existing?.id ?? (isStudioId(initial.requestId) ? initial.requestId : newRequestId()))
  const [current, setCurrent] = useState<StepId>(existing ? 'product' : initial.step)
  const [attachments, setAttachments] = useState<ReferenceAttachment[]>([])
  const [savedAttachments, setSavedAttachments] = useState<StudioAttachment[]>(() =>
    existing?.customisation_attachments?.filter(({ cleanup_pending }) => !cleanup_pending) ?? [])
  const [errors, setErrors] = useState<StepErrors>({})
  const [editing, setEditing] = useState(false)
  const [busy, setBusy] = useState(false)
  const [showSignIn, setShowSignIn] = useState(false)
  const [actionError, setActionError] = useState('')
  const [uploadProgress, setUploadProgress] = useState<{ current: number; total: number }>()
  const operation = useRef(false)
  const heading = useRef<HTMLHeadingElement>(null)
  const errorSummary = useRef<HTMLDivElement>(null)
  const { user, loading: authLoading } = useAuth()
  const navigate = useNavigate()
  const client = useQueryClient()

  const productQuery = useProduct(draft.type === 'existing' ? draft.productSlug || undefined : undefined)
  const productConfiguration = useStudioConfiguration(productQuery.data?.id)
  const matchedProduct = productQuery.data && productConfiguration.data?.productCategory === draft.categoryId
  const category = (matchedProduct ? productConfiguration.data?.categories : configuration.categories)?.find(({ id }) => id === draft.categoryId)
  const product = matchedProduct ? productQuery.data : undefined
  const productSettings = product ? productConfiguration.data?.productSettings : null
  const policy=useQuery({queryKey:[...commerceKey,'policy'],queryFn:studioCommerce.policy,retry:false})
  const filePolicy=policy.data?.allowed_types?policy.data:undefined
  const minimumQuantity = Math.max(filePolicy?.minimum_order_quantity ?? 1, category?.minimumQuantity ?? 1, productSettings?.minimumQuantity ?? 1)
  const activeSteps = steps.filter(({ id }) => id !== 'measurements' || Boolean(category?.measurements?.length))
  const index = Math.max(0, activeSteps.findIndex(({ id }) => id === current))
  const section = activeSteps[index]
  const isReview = current === 'review'
  const designFields = visibleFields(category?.fields ?? [], draft.design)
  const visibleFileKeys = new Set(designFields.filter(({ type }) => type === 'file').map(({ id }) => id))
  const suppliedFileKeys = new Set([...attachments.map(({ fieldKey }) => fieldKey), ...savedAttachments.map(({ field_key }) => field_key)]
    .filter((key): key is string => Boolean(key)))
  const availableFileSlots = Math.max(0, configuration.maxAttachments - savedAttachments.length)

  useEffect(() => {
    if (!existing) saveStudioDraft(scope, draft, category, requestId, current)
  }, [scope, draft, category, requestId, current, existing])

  const update = (patch: Partial<StudioDraft>) => {
    setActionError('')
    setDraft((previous) => ({ ...previous, accepted: false, ...patch }))
  }

  function moveTo(step: StepId) {
    setErrors({})
    setCurrent(step)
    requestAnimationFrame(() => heading.current?.focus())
  }

  function showErrors(nextErrors: StepErrors) {
    setErrors(nextErrors)
    requestAnimationFrame(() => errorSummary.current?.focus())
  }

  function editStep(step: StepId) {
    setEditing(true)
    moveTo(step)
  }

  function validate(step: StepId) {
    return validateStep(step, draft, Boolean(product), category, configuration.maxQuantity, suppliedFileKeys, minimumQuantity)
  }

  function findInvalidStep() {
    return activeSteps.find(({ id }) => id !== 'review' && Object.keys(validate(id)).length)
  }

  function returnToReview() {
    setEditing(false)
    const invalid = findInvalidStep()
    if (invalid) {
      moveTo(invalid.id)
      showErrors(validate(invalid.id))
    } else {
      moveTo('review')
    }
  }

  function requestSignIn() {
    setShowSignIn(true)
    requestAnimationFrame(() => document.getElementById('studio-sign-in')?.scrollIntoView({ block: 'start' }))
  }

  async function persist(submit: boolean) {
    if (operation.current || !user) return
    operation.current = true
    setBusy(true)
    setActionError('')
    try {
      const stored = await saveStudioRequest(requestId, { ...draft, productName: product?.name ?? draft.productName })
      if (!stored.submitted_at) {
        if (submit && savedAttachments.some(({ field_key }) => field_key && !visibleFileKeys.has(field_key))) {
          throw new Error('Remove uploaded files for hidden design fields under Upload references.')
        }
        const pending = attachments.filter(({ fieldKey }) => !fieldKey || visibleFileKeys.has(fieldKey))
        if (pending.length !== attachments.length) {
          throw new Error('Remove local files for hidden design fields under Upload references.')
        }
        if (pending.length) setUploadProgress({ current: 0, total: pending.length })
        for (const [index, item] of pending.entries()) {
          const attachment = await uploadStudioAttachment(requestId, item)
          setAttachments((items) => items.filter(({ id }) => id !== item.id))
          setSavedAttachments((items) => [...items.filter(({ id }) => id !== attachment.id), attachment])
          setUploadProgress({ current: index + 1, total: pending.length })
        }
      }
      if (submit || stored.submitted_at) {
        const submitted = stored.submitted_at ? stored : await submitStudioRequest(requestId, stored.draft_revision)
        if (!submitted.reference) throw new Error('The request did not return a submission reference. Please retry.')
        clearStudioDraft(scope)
        void client.invalidateQueries({ queryKey: studioOrdersKey })
        navigate(`${studioPath}/confirmation?request=${submitted.id}`, { replace: true })
      } else {
        clearStudioDraft(scope)
        void client.invalidateQueries({ queryKey: studioOrdersKey })
        navigate(`/account/custom-orders/${requestId}`, { replace: true })
      }
    } catch (reason) {
      setActionError(reason instanceof Error ? reason.message : 'Couldn’t save your request. Please retry.')
    } finally {
      operation.current = false
      setBusy(false)
      setUploadProgress(undefined)
    }
  }

  async function removeSaved(attachment: StudioAttachment) {
    if (operation.current || !user) return
    operation.current = true
    setBusy(true)
    setActionError('')
    try {
      await removeStudioAttachment(requestId, attachment)
      setSavedAttachments((items) => items.filter(({ id }) => id !== attachment.id))
      void client.invalidateQueries({ queryKey: studioOrdersKey })
    } catch (reason) {
      setActionError(reason instanceof Error ? reason.message : 'Couldn’t remove the file. Please retry.')
    } finally {
      operation.current = false
      setBusy(false)
    }
  }

  function removeLocal(id: string) {
    setAttachments((items) => items.filter((attachment) => attachment.id !== id))
  }

  async function advance(event: FormEvent) {
    event.preventDefault()
    if (isReview && !user) {
      requestSignIn()
      return
    }
    const nextErrors = validate(current)
    if (Object.keys(nextErrors).length) {
      showErrors(nextErrors)
      return
    }
    if (isReview) {
      const invalid = findInvalidStep()
      if (invalid) {
        moveTo(invalid.id)
        showErrors(validate(invalid.id))
        return
      }
      await persist(true)
    } else if (editing) {
      returnToReview()
    } else {
      moveTo(activeSteps[index + 1]?.id ?? 'review')
    }
  }

  function changeType(type: StudioDraft['type']) {
    update({ type, productSlug: '', variantId: '', subcategory: '' })
  }

  const subcategories = [...new Set([...(category?.subcategories ?? []), product?.subcategory].filter((value): value is string => Boolean(value)))]
  if (draft.subcategory && !subcategories.includes(draft.subcategory)) subcategories.push(draft.subcategory)
  if (category && !subcategories.includes('Other')) subcategories.push('Other')

  return <div className={`shell studio-wizard ${product && category ? 'studio-wizard--comparison' : ''}`}>
    <Link to={studioPath} className="studio-backlink"><ArrowLeft size={16} aria-hidden="true" /> Custom Studio</Link>
    <header className="studio-wizard__header"><h1>Build your customisation request</h1></header>
    <nav className="studio-progress" aria-label="Customisation progress">
      <p>Step {index + 1} of {activeSteps.length}</p>
      <ol style={{ gridTemplateColumns: `repeat(${activeSteps.length}, minmax(0, 1fr))` }}>
        {activeSteps.map(({ id, title }, position) => <li key={id} aria-current={id === current ? 'step' : undefined} data-complete={position < index}>
          <span className="studio-progress__number">{position + 1}</span><span className="studio-progress__label">{title}</span>
        </li>)}
      </ol>
    </nav>

    {!user && showSignIn && <StudioSignIn returnTo={returnTo} />}
    <div className={`studio-wizard__layout ${product && category ? 'studio-wizard__layout--comparison' : ''}`}>
      <form aria-labelledby="studio-step-title" className="studio-form" onSubmit={(event) => void advance(event)} noValidate>
        <h2 tabIndex={-1} ref={heading} id="studio-step-title">{section.title}</h2>
        <p className="studio-form__intro">{section.copy}</p>
        <div tabIndex={-1} ref={errorSummary} role="alert" className="studio-form__errors" hidden={!Object.keys(errors).length}>
          <p>Check the following fields to continue.</p>
          <ul>{Object.entries(errors).map(([key, message]) => <li key={key}><a href={`#studio-${key}`}>{message}</a></li>)}</ul>
        </div>

        <fieldset className="studio-step-controls" disabled={busy}>
        {current === 'product' && <div className="studio-field-grid">
          <StudioSelect id="studio-type" label="Customisation type" required options={requestTypes} value={draft.type} error={errors.type}
            onChange={(type) => changeType(requestTypes.find(({ value }) => value === type)?.value ?? '')} />
          <StudioSelect id="studio-categoryId" label="Category" required options={configuration.categories.map(({ id, label }) => ({ value: id, label }))}
            value={draft.categoryId} error={errors.categoryId} onChange={(categoryId) => update({
              categoryId, subcategory: '', productSlug: '', variantId: '', design: {}, measurementMode: '', standardSize: '', measurements: {},
            })} />
          {category && <StudioSelect id="studio-subcategory" label="Subcategory" value={draft.subcategory} options={selectOptions(subcategories)}
            onChange={(subcategory) => update({ subcategory })} />}
          {draft.type === 'original' && <StudioInput id="studio-productName" label="Product name" placeholder="For example, embroidered wedding blouse"
            value={draft.productName} maxLength={160} required error={errors.productName} onChange={(productName) => update({ productName })} />}
          {draft.type === 'existing' && category && <ProductPicker key={category.id} category={category} slug={draft.productSlug}
            selected={product} error={errors.product} onOriginal={() => changeType('original')}
            onSelect={(selected) => update({ productSlug: selected?.slug ?? '', variantId: '', subcategory: selected?.subcategory ?? '' })} />}
          {draft.type === 'existing' && draft.productSlug && productQuery.isPending && <p className="studio-wide" role="status">Loading the original product…</p>}
          {draft.type === 'existing' && productConfiguration.isError && <p role="alert">Couldn’t check product eligibility. <button className="text-link" type="button" onClick={() => void productConfiguration.refetch()}>Retry</button></p>}
          {draft.type === 'existing' && productQuery.isError && <p className="studio-wide" role="alert">The original product couldn’t be loaded. <button className="text-link" type="button" onClick={() => void productQuery.refetch()}>Retry</button> or select another piece.</p>}
          {draft.type === 'existing' && product && <ProductName value={product.name} />}
          {category && (productSettings?.instructions || productSettings?.additionalPricePaise != null ||
            category.indicativePricePaise != null || productSettings?.productionDays || category.productionDays) && <div className="studio-wide">
            {productSettings?.instructions && <p>{productSettings.instructions}</p>}
            {productSettings?.additionalPricePaise != null ? <p>Indicative customisation charge {formatPrice(productSettings.additionalPricePaise/100)}</p>
              : category.indicativePricePaise != null && <p>Indicative price {formatPrice(category.indicativePricePaise/100)}</p>}
            {(productSettings?.productionDays || category.productionDays) &&
              <p>Estimated production time {productSettings?.productionDays ?? category.productionDays} days.</p>}
          </div>}
          <StudioInput id="studio-occasion" label="Occasion" value={draft.occasion} maxLength={120} placeholder="E.g. wedding reception"
            onChange={(occasion) => update({ occasion })} />
          <Quantity minimum={minimumQuantity} value={draft.quantity} error={errors.quantity} onChange={(quantity) => update({ quantity })} />
        </div>}

        {current === 'design' && <div className="studio-field-grid">
          {designFields.map((field) => <div key={field.id} className={['textarea', 'file'].includes(field.type) ? 'studio-wide' : undefined}>
            {field.type === 'file' ? <>
              <StudioFileInput id={`studio-${field.id}`} label={field.label} describedBy={errors[field.id] ? `studio-${field.id}-error` : undefined}
                accept={filePolicy?.allowed_types.join(',')??referenceFileAccept} multiple onFiles={(files) => {
                  const result = collectReferenceFiles(attachments, files, availableFileSlots, field.id, filePolicy)
                  setAttachments(result.attachments)
                  setActionError(result.errors.join(' '))
                }} />
              {field.hint && <small>{field.hint}</small>}
              {errors[field.id] && <p className="studio-field__error" id={`studio-${field.id}-error`}>{errors[field.id]}</p>}
              <AttachmentList attachments={attachments.filter(({ fieldKey }) => fieldKey === field.id)} onRemove={removeLocal} />
            </> : <DynamicField field={field} value={fieldValue(field, draft.design)} error={errors[field.id]}
              onChange={(value) => update({ design: { ...draft.design, [field.id]: value } })} />}
          </div>)}
        </div>}

        {current === 'measurements' && category && <Measurements draft={draft} category={category} errors={errors} update={update} />}
        {current === 'references' && <>
          <ReferenceUploader attachments={attachments} description={draft.referenceDescription} maxFiles={availableFileSlots} policy={filePolicy}
            onChange={(files) => { setAttachments(files); update({}) }} onDescription={(referenceDescription) => update({ referenceDescription })} />
          {savedAttachments.length > 0 && <ul className="studio-attachments" aria-label="Uploaded references">
            {savedAttachments.map((attachment) => <li key={attachment.id}><span>{attachment.filename}</span>
              <button type="button" className="text-link" onClick={() => void removeSaved(attachment)}>Remove</button></li>)}
          </ul>}
        </>}
        {current === 'delivery' && <Delivery draft={draft} update={update} errors={errors} />}
        {isReview && <Review draft={draft} category={category} product={product} attachments={attachments} savedAttachments={savedAttachments}
          errors={errors} update={update} onEdit={editStep} />}

        <div className="studio-form__actions">
          {index > 0 ? <Button variant="outline" type="button" onClick={() => moveTo(activeSteps[index - 1].id)}><ArrowLeft /> Back</Button>
            : <Button variant="outline" to={studioPath}><ArrowLeft /> Back</Button>}
          {user && <Button variant="text" type="button" onClick={() => void persist(false)}>Save draft</Button>}
          {!user && !showSignIn && <Button variant="text" type="button" onClick={requestSignIn}>Sign in</Button>}
          <Button type="submit" disabled={authLoading}>{isReview ? 'Submit Customisation Request' : editing ? 'Save and return to review' : 'Continue'}{!isReview && <ArrowRight />}</Button>
        </div>
        </fieldset>
        {uploadProgress && <div className="studio-submission" role="status">
          <p>Uploading references ({uploadProgress.current} of {uploadProgress.total} complete)</p>
          <progress aria-label="Reference upload progress" value={uploadProgress.current} max={uploadProgress.total} />
        </div>}
        {busy && !uploadProgress && <p role="status">Saving your request…</p>}
        {actionError && <p role="alert" className="studio-field__error">{actionError}</p>}
      </form>
      {product && category && <OriginalProduct product={product} category={category} variantId={draft.variantId} />}
    </div>
  </div>
}

import { useEffect, useRef, useState, type FormEvent } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { ArrowLeft, ArrowRight } from 'lucide-react'
import { Button } from '../../components/common/Button'
import { useProduct } from '../../hooks/useCatalog'
import { usePageMeta } from '../../hooks/usePageMeta'
import { selectOptions, getProductStudioCategory, getStudioCategory, requestTypes, studioCategories, studioPath, submissionMessage, type RequestType } from './config'
import { readStudioDraft, saveStudioDraft, steps, validateStep, type ReferenceAttachment, type StepErrors, type StepId, type StudioDraft } from './draft'
import { DynamicField, StudioInput, StudioSelect } from './Fields'
import { OriginalProduct, ProductPicker } from './ProductSelection'
import { ReferenceUploader } from './References'
import { Delivery, Measurements, ProductName, Quantity, Review } from './WizardSections'
import './studio.css'

export default function StudioWizard({ mode = '' }: { mode?: RequestType | '' }) {
  const [search] = useSearchParams()
  const slug = mode === 'existing' ? search.get('product') || undefined : undefined
  const variantId = search.get('variant') ?? ''
  const prefill = useProduct(slug)
  const category = prefill.data ? getProductStudioCategory(prefill.data) : getStudioCategory(search.get('category') ?? '')
  usePageMeta('Customisation request', 'Prepare your Factory1800 Custom Studio design brief.', { noindex: true })

  if (slug && prefill.isPending) return <div className="shell studio-status" role="status"><h1>Custom Studio</h1><p>Loading your original product…</p></div>
  if (slug && (prefill.isError || !category)) return <div className="shell studio-status">
    <h1>We couldn’t open this product</h1>
    <p>The piece may be unavailable or outside the Custom Studio catalogue.</p>
    <div className="studio-actions">
      {prefill.isError && <Button type="button" variant="outline" onClick={() => void prefill.refetch()}>Retry</Button>}
      <Button to={`${studioPath}/customise`}>Choose another product</Button>
    </div>
  </div>

  const scope = JSON.stringify([mode, slug ?? '', category?.id ?? '', variantId])
  return <Wizard key={scope} scope={scope} defaults={{
    type: mode,
    categoryId: category?.id ?? '',
    subcategory: prefill.data?.subcategory ?? '',
    productSlug: prefill.data?.slug ?? '',
    variantId,
  }} />
}

function Wizard({ scope, defaults }: { scope: string; defaults: Partial<StudioDraft> }) {
  const [draft, setDraft] = useState(() => readStudioDraft(scope, defaults))
  const [current, setCurrent] = useState<StepId>('product')
  const [attachments, setAttachments] = useState<ReferenceAttachment[]>([])
  const [errors, setErrors] = useState<StepErrors>({})
  const [editing, setEditing] = useState(false)
  const [attempted, setAttempted] = useState(false)
  const heading = useRef<HTMLHeadingElement>(null)
  const errorSummary = useRef<HTMLDivElement>(null)
  const submissionStatus = useRef<HTMLParagraphElement>(null)

  const category = getStudioCategory(draft.categoryId)
  const productQuery = useProduct(draft.type === 'existing' ? draft.productSlug || undefined : undefined)
  const product = productQuery.data && getProductStudioCategory(productQuery.data)?.id === category?.id ? productQuery.data : undefined
  const activeSteps = steps.filter(({ id }) => id !== 'measurements' || !category || category.measurements)
  const index = activeSteps.findIndex(({ id }) => id === current)
  const section = activeSteps[index]
  const isReview = current === 'review'

  useEffect(() => saveStudioDraft(scope, draft), [scope, draft])

  const update = (patch: Partial<StudioDraft>) => {
    setAttempted(false)
    setDraft((previous) => ({ ...previous, accepted: false, ...patch }))
  }

  function moveTo(step: StepId) {
    setErrors({})
    setAttempted(false)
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

  function returnToReview() {
    setEditing(false)
    const invalid = activeSteps.find(({ id }) => id !== 'review' && Object.keys(validateStep(id, draft, Boolean(product))).length)
    if (invalid) {
      moveTo(invalid.id)
      showErrors(validateStep(invalid.id, draft, Boolean(product)))
    } else {
      moveTo('review')
    }
  }

  function advance(event: FormEvent) {
    event.preventDefault()
    const nextErrors = validateStep(current, draft, Boolean(product))
    if (Object.keys(nextErrors).length) {
      showErrors(nextErrors)
      return
    }
    if (isReview) {
      const invalid = activeSteps.find(({ id }) => Object.keys(validateStep(id, draft, Boolean(product))).length)
      if (invalid) {
        moveTo(invalid.id)
        showErrors(validateStep(invalid.id, draft, Boolean(product)))
        return
      }
      setErrors({})
      setAttempted(true)
      requestAnimationFrame(() => submissionStatus.current?.focus())
    } else if (editing) {
      returnToReview()
    } else {
      moveTo(activeSteps[index + 1].id)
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

    <div className={`studio-wizard__layout ${product && category ? 'studio-wizard__layout--comparison' : ''}`}>
      <form aria-labelledby="studio-step-title" className="studio-form" onSubmit={advance} noValidate>
        <h2 tabIndex={-1} ref={heading} id="studio-step-title">{section.title}</h2>
        <p className="studio-form__intro">{section.copy}</p>
        <div tabIndex={-1} ref={errorSummary} role="alert" className="studio-form__errors" hidden={!Object.keys(errors).length}>
          <p>Check the following fields to continue.</p>
          <ul>{Object.entries(errors).map(([key, message]) => <li key={key}><a href={`#studio-${key}`}>{message}</a></li>)}</ul>
        </div>

        {current === 'product' && <div className="studio-field-grid">
          <StudioSelect id="studio-type" label="Customisation type" required options={requestTypes} value={draft.type} error={errors.type}
            onChange={(type) => changeType(requestTypes.find(({ value }) => value === type)?.value ?? '')} />
          <StudioSelect id="studio-categoryId" label="Category" required options={studioCategories.map(({ id, label }) => ({ value: id, label }))}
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
          {draft.type === 'existing' && productQuery.isError && <p className="studio-wide" role="alert">The original product couldn’t be loaded. <button className="text-link" type="button" onClick={() => void productQuery.refetch()}>Retry</button> or select another piece.</p>}
          {draft.type === 'existing' && product && <ProductName value={product.name} />}
          <StudioInput id="studio-occasion" label="Occasion" value={draft.occasion} maxLength={120} placeholder="E.g. wedding reception"
            onChange={(occasion) => update({ occasion })} />
          <Quantity value={draft.quantity} error={errors.quantity} onChange={(quantity) => update({ quantity })} />
        </div>}

        {current === 'design' && <div className="studio-field-grid">
          {category?.fields.map((field) => <div key={field.id} className={field.type === 'textarea' ? 'studio-wide' : undefined}>
            <DynamicField field={field} value={draft.design[field.id]} error={errors[field.id]}
              onChange={(value) => update({ design: { ...draft.design, [field.id]: value } })} />
          </div>)}
        </div>}

        {current === 'measurements' && category && <Measurements draft={draft} category={category} errors={errors} update={update} />}
        {current === 'references' && <ReferenceUploader attachments={attachments} description={draft.referenceDescription} onChange={(files) => {
          setAttachments(files)
          update({})
        }}
          onDescription={(referenceDescription) => update({ referenceDescription })} />}
        {current === 'delivery' && <Delivery draft={draft} update={update} errors={errors} />}
        {isReview && <Review draft={draft} category={category} product={product} attachments={attachments} errors={errors} update={update} onEdit={editStep} />}

        {isReview && <div className="studio-submission">
          <p>Phase 1 lets you prepare and review your brief. Online submission opens in Phase 2.</p>
          {attempted && <p role="status" tabIndex={-1} ref={submissionStatus}>{submissionMessage}</p>}
        </div>}

        <div className="studio-form__actions">
          {index > 0 ? <Button variant="outline" type="button" onClick={() => moveTo(activeSteps[index - 1].id)}><ArrowLeft /> Back</Button>
            : <Button variant="outline" to={studioPath}><ArrowLeft /> Back</Button>}
          <Button type="submit">{isReview ? 'Submit Customisation Request' : editing ? 'Save and return to review' : 'Continue'}{!isReview && <ArrowRight />}</Button>
        </div>
      </form>
      {product && category && <OriginalProduct product={product} category={category} variantId={draft.variantId} />}
    </div>
  </div>
}

import type { ReactNode } from 'react'
import { Link } from 'react-router-dom'
import type { Product } from '../../types'
import { formatPrice } from '../../lib/format'
import { fieldValue, selectOptions, measurementModes, measurementUnits, standardSizes, studioFieldDisplayValue, visibleFields, type StudioCategory } from './config'
import { localToday, requestTypeLabel, steps, type ReferenceAttachment, type StepErrors, type StepId, type StudioDraft, type FieldValue } from './draft'
import { DynamicField, Field, StudioInput, StudioSelect } from './Fields'
import { AttachmentList } from './References'
import type { StudioAttachment } from './api'

type UpdateDraft = (patch: Partial<StudioDraft>) => void

export function Measurements({ draft, category, update, errors }: {
  draft: StudioDraft
  category: StudioCategory
  update: UpdateDraft
  errors: StepErrors
}) {
  return <>
    <details className="studio-guide">
      <summary>Measurement guide</summary>
      <p>Use a soft tape and measure over light clothing. Keep it level around the fullest part of your chest and hips, and measure your waist at its natural narrowest point. Measure shoulder width seam to seam. For sleeves and garment length, measure from the shoulder to the desired end point.</p>
    </details>
    <div className="studio-field-grid">
      <StudioSelect id="studio-measurementMode" label="Sizing method" value={draft.measurementMode} error={errors.measurementMode}
        options={selectOptions(measurementModes)} placeholder="Decide on sizing later" onChange={(measurementMode) => update({ measurementMode })} />
      {draft.measurementMode === measurementModes[0] && <StudioSelect id="studio-standardSize" label="Standard size" required
        options={selectOptions(standardSizes)} value={draft.standardSize} onChange={(standardSize) => update({ standardSize })} error={errors.standardSize} />}
      {draft.measurementMode === measurementModes[1] && <>
        <StudioSelect id="studio-unit" label="Measurement unit" value={draft.unit} options={selectOptions(measurementUnits)}
          onChange={(unit) => {
            if (unit && unit !== draft.unit) {
              const factor = unit === 'cm' ? 2.54 : 1 / 2.54
              const measurements = { ...draft.measurements }
              for (const { id } of category.measurements ?? []) {
                const value = Number(measurements[id])
                if (value > 0) measurements[id] = Number((value * factor).toFixed(3))
              }
              update({ unit, measurements })
            }
          }} hint="Changing units converts entered measurements." />
        {visibleFields(category.measurements ?? [], draft.measurements).map((field) => <DynamicField key={field.id} field={field} unit={draft.unit} value={fieldValue(field,draft.measurements)} error={errors[field.id]}
          onChange={(value) => update({ measurements: { ...draft.measurements, [field.id]: value } })} />)}
        <div className="studio-wide"><DynamicField field={{ id: 'additional', label: 'Additional measurements', type: 'textarea', hint: 'Include a unit for each measurement you describe.' }}
          value={draft.measurements.additional} onChange={(value) => update({ measurements: { ...draft.measurements, additional: value } })} /></div>
      </>}
    </div>
  </>
}

export function Quantity({ value, onChange, error, minimum = 1 }: { value: string; minimum?: number; onChange: (value: string) => void; error?: string }) {
  return <StudioInput id="studio-quantity" label="Quantity" type="number" required min={minimum} step={1} value={value} onChange={onChange} error={error} />
}

export function Delivery({ draft, update, errors }: { draft: StudioDraft; update: UpdateDraft; errors: StepErrors }) {
  const today = localToday()
  return <div className="studio-field-grid">
    <StudioInput id="studio-minBudget" label="Minimum budget (₹)" type="number" min={0} step=".01" value={draft.minBudget}
      onChange={(minBudget) => update({ minBudget })} error={errors.minBudget} />
    <StudioInput id="studio-maxBudget" label="Maximum budget (₹)" type="number" min={0} step=".01" value={draft.maxBudget}
      onChange={(maxBudget) => update({ maxBudget })} error={errors.maxBudget} />
    <StudioInput id="studio-deliveryDate" label="Required delivery date" type="date" min={today} value={draft.deliveryDate}
      onChange={(deliveryDate) => update({ deliveryDate })} error={errors.deliveryDate} />
    <StudioInput id="studio-occasionDate" label="Occasion date" type="date" min={today} value={draft.occasionDate}
      onChange={(occasionDate) => update({ occasionDate })} error={errors.occasionDate} />
    <Quantity value={draft.quantity} onChange={(quantity) => update({ quantity })} error={errors.quantity} />
    <StudioInput id="studio-pin" label="Delivery PIN code" required inputMode="numeric" autoComplete="postal-code" maxLength={6}
      value={draft.pin} onChange={(pin) => update({ pin })} error={errors.pin} />
    <div className="studio-wide"><DynamicField field={{ id: 'instructions', label: 'Special instructions', type: 'textarea' }}
      value={draft.instructions} onChange={(value) => update({ instructions: String(value) })} /></div>
    <h3 className="studio-wide studio-contact-heading">Contact details</h3>
    <StudioInput id="studio-name" label="Customer name" required autoComplete="name" maxLength={120} value={draft.name}
      onChange={(name) => update({ name })} error={errors.name} />
    <StudioInput id="studio-email" label="Email" type="email" required autoComplete="email" maxLength={254} value={draft.email}
      onChange={(email) => update({ email })} error={errors.email} />
    <StudioInput id="studio-phone" label="Phone number" type="tel" required autoComplete="tel" maxLength={24} value={draft.phone}
      onChange={(phone) => update({ phone })} error={errors.phone} />
  </div>
}

type ReviewRow = [label: string, value: ReactNode]
function ReviewSection({ step, rows, empty, children, onEdit }: {
  step: StepId
  rows: ReviewRow[]
  empty?: string
  children?: ReactNode
  onEdit: (step: StepId) => void
}) {
  const title = steps.find(({ id }) => id === step)?.title
  const visible = rows.filter(([, value]) => value !== '' && value != null)
  return <section className="studio-review__section">
    <header><h3>{title}</h3><button className="text-link" type="button" onClick={() => onEdit(step)} aria-label={`Edit ${title?.toLowerCase()}`}>Edit</button></header>
    {visible.length > 0 && <dl>{visible.map(([label, value]) => <div key={label}><dt>{label}</dt><dd>{value}</dd></div>)}</dl>}
    {visible.length === 0 && empty && <p>{empty}</p>}
    {children}
  </section>
}

function displayValue(value: FieldValue | undefined, colour?: boolean) {
  if (typeof value === 'boolean') return value ? 'Yes' : 'No'
  if (Array.isArray(value)) return value.join(', ')
  if (colour && typeof value === 'string' && value) return <span className="studio-review-colour"><i style={{ backgroundColor: value }} aria-hidden="true" />{value.toUpperCase()}</span>
  return value
}

const budgetFormat = new Intl.NumberFormat('en-IN', { style: 'currency', currency: 'INR' })

function dateLabel(date: string) {
  return date && new Intl.DateTimeFormat('en-IN', { dateStyle: 'medium' }).format(new Date(`${date}T00:00:00`))
}

export function Review({ draft, category, product, attachments, savedAttachments, errors, update, onEdit }: {
  draft: StudioDraft
  category?: StudioCategory
  product?: Product
  attachments: ReferenceAttachment[]
  savedAttachments: StudioAttachment[]
  errors: StepErrors
  update: UpdateDraft
  onEdit: (step: StepId) => void
}) {
  const variant = product?.variants.find(({ id }) => id === draft.variantId)
  const custom = draft.measurementMode === measurementModes[1]
  const designRows: ReviewRow[] = visibleFields(category?.fields ?? [], draft.design).filter(({ type }) => type !== 'file')
    .map((field) => [field.label, displayValue(studioFieldDisplayValue(field, fieldValue(field, draft.design)), field.type === 'colour')])
  const measurementRows: ReviewRow[] = [['Sizing method', draft.measurementMode]]
  if (draft.measurementMode === measurementModes[0]) measurementRows.push(['Standard size', draft.standardSize])
  if (custom) {
    measurementRows.push(['Unit', draft.unit])
    for (const field of visibleFields(category?.measurements ?? [], draft.measurements)) {
      const value = fieldValue(field,draft.measurements)
      if (value) measurementRows.push([field.label, field.type === 'measurement' ? `${value} ${draft.unit}` : displayValue(value)])
    }
    measurementRows.push(['Additional measurements', displayValue(draft.measurements.additional)])
  }

  return <div className="studio-review">
    <ReviewSection step="product" onEdit={onEdit} rows={[
      ['Customisation type', requestTypeLabel(draft.type)], ['Category', category?.label], ['Subcategory', draft.subcategory],
      ['Product name', product?.name ?? draft.productName], ['Catalogue product ID', product?.id],
      ['Catalogue price', product ? formatPrice(variant?.price ?? product.price) : ''],
      ['Occasion', draft.occasion], ['Quantity', draft.quantity],
    ]} />
    <ReviewSection step="design" onEdit={onEdit} rows={designRows} empty="No design preferences added." />
    {category?.measurements && <ReviewSection step="measurements" onEdit={onEdit} rows={measurementRows} empty="Sizing to be decided." />}
    <ReviewSection step="references" onEdit={onEdit} rows={[[ 'Reference descriptions', draft.referenceDescription ]]} empty={attachments.length || savedAttachments.length ? undefined : 'No references added.'}>
      <AttachmentList attachments={attachments} />
      {savedAttachments.length > 0 && <ul>{savedAttachments.map((attachment) => <li key={attachment.id}>{attachment.filename}</li>)}</ul>}
    </ReviewSection>
    <ReviewSection step="delivery" onEdit={onEdit} rows={[
      ['Minimum budget', draft.minBudget && budgetFormat.format(Number(draft.minBudget))], ['Maximum budget', draft.maxBudget && budgetFormat.format(Number(draft.maxBudget))],
      ['Required delivery date', dateLabel(draft.deliveryDate)], ['Occasion date', dateLabel(draft.occasionDate)],
      ['Delivery PIN code', draft.pin], ['Special instructions', draft.instructions], ['Customer name', draft.name], ['Email', draft.email], ['Phone number', draft.phone],
    ]} />
    <div className="studio-terms">
      <label className="studio-choice" htmlFor="studio-accepted">
        <input type="checkbox" id="studio-accepted" checked={draft.accepted} required onChange={(event) => update({ accepted: event.target.checked })}
          aria-invalid={errors.accepted ? true : undefined} aria-describedby={errors.accepted ? 'studio-accepted-error' : undefined} />
        <span>I agree to the terms and conditions.</span>
      </label>
      <Link className="text-link" to="/terms" target="_blank" rel="noopener">Read the terms and conditions <span className="sr-only">(opens in a new tab)</span></Link>
      {errors.accepted && <small className="studio-field__error" id="studio-accepted-error">{errors.accepted}</small>}
    </div>
  </div>
}

export function ProductName({ value }: { value: string }) {
  return <Field id="studio-catalogue-name" label="Product name">{(attrs) => <input {...attrs} value={value} readOnly />}</Field>
}

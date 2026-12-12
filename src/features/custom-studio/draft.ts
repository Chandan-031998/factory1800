import { fieldValue, measurementModes, requestTypes, visibleFields, type FieldValues, type RequestType, type StudioCategory } from './config'
export type { FieldValue } from './config'

export interface ReferenceAttachment {
  id: string
  file: File
  isImage: boolean
  fieldKey?: string
}

export interface StudioDraft {
  type: RequestType | ''
  categoryId: string
  subcategory: string
  productSlug: string
  variantId: string
  productName: string
  occasion: string
  quantity: string
  design: FieldValues
  measurementMode: string
  standardSize: string
  unit: string
  measurements: FieldValues
  referenceDescription: string
  minBudget: string
  maxBudget: string
  deliveryDate: string
  occasionDate: string
  pin: string
  instructions: string
  name: string
  email: string
  phone: string
  accepted: boolean
}

type SessionDraft = Pick<StudioDraft,
  'type' | 'categoryId' | 'subcategory' | 'productSlug' | 'variantId' | 'quantity' |
  'minBudget' | 'maxBudget' | 'deliveryDate' | 'occasionDate'> & { design: FieldValues; step: StepId; requestId: string }

const emptyDraft: StudioDraft = {
  type: '', categoryId: '', subcategory: '', productSlug: '', variantId: '', productName: '', occasion: '', quantity: '1',
  design: {}, measurementMode: '', standardSize: '', unit: 'cm', measurements: {}, referenceDescription: '',
  minBudget: '', maxBudget: '', deliveryDate: '', occasionDate: '', pin: '', instructions: '', name: '', email: '', phone: '', accepted: false,
}

const sessionKey = (scope: string) => `factory1800:custom-studio:v2:${scope}`
export const isStudioId = (value: string | null): value is string => Boolean(value && /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(value))

export function readStudioDraft(scope: string, defaults: Partial<StudioDraft>) {
  try {
    const raw = sessionStorage.getItem(sessionKey(scope))
    if (raw) {
      const cached = JSON.parse(raw) as SessionDraft
      const { requestId, step, ...data } = cached
      // Copy only fields that the current version writes to session storage.
      const { type, categoryId, subcategory, productSlug, variantId, quantity, minBudget, maxBudget, deliveryDate, occasionDate, design } = data
      return { draft: { ...emptyDraft, ...defaults, type, categoryId, subcategory, productSlug, variantId, quantity,
        minBudget, maxBudget, deliveryDate, occasionDate, design }, requestId, step }
    }
  } catch {
    // The in-memory wizard is available when browser storage is disabled.
  }
  return { draft: { ...emptyDraft, ...defaults }, requestId: '', step: 'product' as StepId }
}

export function restoreStudioDraft(draft: Partial<StudioDraft>): StudioDraft {
  return { ...emptyDraft, ...draft, accepted: false }
}

export function saveStudioDraft(scope: string, draft: StudioDraft, category: StudioCategory | undefined, requestId: string, step: StepId) {
  const { type, categoryId, subcategory, productSlug, variantId, quantity, minBudget, maxBudget, deliveryDate, occasionDate } = draft
  const design: FieldValues = {}
  for (const field of category?.fields ?? []) {
    const value = draft.design[field.id]
    const choices = (field.options ?? []).map((option) => option.value)
    if ((field.type === 'select' || field.type === 'radio') && typeof value === 'string' && choices.includes(value)) design[field.id] = value
    if (field.type === 'multiselect' && Array.isArray(value)) design[field.id] = value.filter((entry) => choices.includes(entry))
    if (field.type === 'checkbox' && typeof value === 'boolean') design[field.id] = value
    if (field.type === 'colour' && typeof value === 'string' && /^#[0-9a-f]{6}$/i.test(value)) design[field.id] = value
  }
  const snapshot: SessionDraft = { type, categoryId, subcategory, productSlug, variantId, quantity, minBudget, maxBudget,
    deliveryDate, occasionDate, design, requestId, step }
  try {
    sessionStorage.setItem(sessionKey(scope), JSON.stringify(snapshot))
  } catch {
    // The draft remains in memory for the rest of this visit.
  }
}

export function clearStudioDraft(scope: string) {
  try { sessionStorage.removeItem(sessionKey(scope)) } catch { /* Storage may be disabled. */ }
}

export const steps = [
  { id: 'product', title: 'Select product', copy: 'Choose a catalogue piece or tell us what you’d like to create.' },
  { id: 'design', title: 'Design preferences', copy: 'Share the details you have in mind. Leave the rest open.' },
  { id: 'measurements', title: 'Measurements', copy: 'Choose a standard size or provide custom measurements.' },
  { id: 'references', title: 'Upload references', copy: 'Add photos, sketches or a PDF to show what you have in mind.' },
  { id: 'delivery', title: 'Budget and delivery', copy: 'Share your budget, timings and contact details.' },
  { id: 'review', title: 'Review', copy: 'Check your details and edit any section before submitting.' },
] as const

export type StepId = (typeof steps)[number]['id']
export type StepErrors = Record<string, string>

export const requestTypeLabel = (type: StudioDraft['type']) => requestTypes.find((entry) => entry.value === type)?.label ?? ''

export function localToday() {
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Asia/Kolkata', year: 'numeric', month: '2-digit', day: '2-digit',
  }).formatToParts()
  return ['year', 'month', 'day'].map((name) => parts.find(({ type }) => type === name)?.value).join('-')
}

export const isQuantityValid = (value: string) => Number.isSafeInteger(Number(value)) && Number(value) >= 1

export function validateStep(
  step: StepId, draft: StudioDraft, productReady: boolean, category: StudioCategory | undefined,
  maxQuantity: number, fileFields: ReadonlySet<string>, minimumQuantity = 1,
): StepErrors {
  const errors: StepErrors = {}
  if (step === 'product') {
    if (!draft.type) errors.type = 'Choose a customisation type.'
    if (!category) errors.categoryId = 'Choose a category.'
    if (draft.type === 'existing' && category && !productReady) errors.product = 'Select an available catalogue listing.'
    if (draft.type === 'original' && !draft.productName.trim()) errors.productName = 'Enter a name for your piece.'
    if (!isQuantityValid(draft.quantity) || Number(draft.quantity) < minimumQuantity || Number(draft.quantity) > maxQuantity) errors.quantity = `Enter a whole quantity from ${minimumQuantity} to ${maxQuantity}.`
  }

  if (step === 'design' || (step === 'measurements' && draft.measurementMode === measurementModes[1])) {
    const values = step === 'design' ? draft.design : draft.measurements
    const fields = step === 'design' ? category?.fields : category?.measurements
    for (const field of visibleFields(fields ?? [], values)) {
      const value = fieldValue(field, values)
      const empty = value === undefined || value === '' || (Array.isArray(value) && !value.length)
      if (field.type === 'file') {
        if (field.required && !fileFields.has(field.id)) errors[field.id] = `Attach a file for ${field.label.toLowerCase()}.`
        continue
      }
      if (field.required && (empty || value === false || (typeof value === 'string' && !value.trim()))) {
        errors[field.id] = `Complete ${field.label.toLowerCase()}.`
        continue
      }
      if (empty) continue
      const minimum = field.min ?? (field.type === 'measurement' ? .01 : undefined)
      if (field.type === 'number' || field.type === 'measurement') {
        const number = Number(value)
        if (!Number.isFinite(number) || (minimum !== undefined && number < minimum) || (field.max !== undefined && number > field.max)) {
          errors[field.id] = `Enter a valid value for ${field.label.toLowerCase()}.`
        }
      }
      if (field.validation?.maxSelections && Array.isArray(value) && value.length > field.validation.maxSelections) {
        errors[field.id] = `Select no more than ${field.validation.maxSelections} options.`
      }
      if ((field.type === 'text' || field.type === 'textarea') && typeof value === 'string') {
        const length = value.trim().length
        if (length < (field.validation?.minLength ?? 0) || length > (field.validation?.maxLength ?? 2000)) {
          errors[field.id] = `Check the length of ${field.label.toLowerCase()}.`
        }
      }
    }
  }

  if (step === 'measurements' && draft.measurementMode === measurementModes[0] && !draft.standardSize) {
    errors.standardSize = 'Choose a standard size.'
  }
  if (step === 'measurements' && draft.measurementMode === measurementModes[1]) {
    const fields = visibleFields(category?.measurements ?? [], draft.measurements)
    const entered = fields.filter((field) => fieldValue(field,draft.measurements))
    if (!entered.length && !String(draft.measurements.additional ?? '').trim()) errors.measurementMode = 'Enter at least one custom measurement.'

  }

  if (step === 'delivery') {
    for (const key of ['minBudget', 'maxBudget'] as const) {
      const value = draft[key]
      if (value && (!Number.isFinite(Number(value)) || Number(value) < 0)) errors[key] = 'Enter a budget of ₹0 or more.'
      else if (value && !/^(?:\d+(?:\.\d{0,2})?|\.\d{1,2})$/.test(value)) errors[key] = 'Enter a budget with up to two decimal places.'
    }
    if (draft.minBudget && draft.maxBudget && Number(draft.maxBudget) < Number(draft.minBudget)) {
      errors.maxBudget = 'The maximum budget must be at least the minimum.'
    }
    const today = localToday()
    for (const key of ['deliveryDate', 'occasionDate'] as const) {
      const date = draft[key]
      if (date && (!/^\d{4}-\d{2}-\d{2}$/.test(date) || !Number.isFinite(Date.parse(date)))) errors[key] = 'Enter a valid date.'
      else if (date && date < today) errors[key] = 'Choose today or a future date.'
    }
    if (!errors.deliveryDate && !errors.occasionDate && draft.deliveryDate && draft.occasionDate && draft.deliveryDate > draft.occasionDate) {
      errors.deliveryDate = 'Choose a delivery date on or before your occasion.'
    }
    if (!isQuantityValid(draft.quantity) || Number(draft.quantity) < minimumQuantity || Number(draft.quantity) > maxQuantity) errors.quantity = `Enter a whole quantity from ${minimumQuantity} to ${maxQuantity}.`
    if (!/^[1-9]\d{5}$/.test(draft.pin.trim())) errors.pin = 'Enter a valid 6-digit delivery PIN code.'
    if (!draft.name.trim()) errors.name = 'Enter your name.'
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(draft.email.trim())) errors.email = 'Enter a valid email address.'
    if (!/^(?:\+91)?[6-9]\d{9}$/.test(draft.phone.replace(/[\s()-]/g, ''))) errors.phone = 'Enter a valid 10-digit Indian mobile number, with or without +91.'
  }

  if (step === 'review' && !draft.accepted) errors.accepted = 'Accept the terms to continue.'
  return errors
}

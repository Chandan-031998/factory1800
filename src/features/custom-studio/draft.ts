import { getStudioCategory, measurementModes, requestTypes, type RequestType } from './config'

export type FieldValue = string | string[] | boolean
export type FieldValues = Record<string, FieldValue>
export interface ReferenceAttachment {
  id: string
  file: File
  isImage: boolean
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
  'type' | 'categoryId' | 'subcategory' | 'productSlug' | 'variantId' | 'quantity' | 'design' |
  'measurementMode' | 'standardSize' | 'unit' | 'minBudget' | 'maxBudget' | 'deliveryDate' | 'occasionDate'>

const emptyDraft: StudioDraft = {
  type: '', categoryId: '', subcategory: '', productSlug: '', variantId: '', productName: '', occasion: '', quantity: '1',
  design: {}, measurementMode: '', standardSize: '', unit: 'cm', measurements: {}, referenceDescription: '',
  minBudget: '', maxBudget: '', deliveryDate: '', occasionDate: '', pin: '', instructions: '', name: '', email: '', phone: '', accepted: false,
}

const sessionKey = (scope: string) => `factory1800:custom-studio:v1:${scope}`

export function readStudioDraft(scope: string, defaults: Partial<StudioDraft>): StudioDraft {
  try {
    const raw = sessionStorage.getItem(sessionKey(scope))
    if (raw) return { ...emptyDraft, ...defaults, ...(JSON.parse(raw) as SessionDraft) }
  } catch {
    // The in-memory wizard still works when browser storage is unavailable.
  }
  return { ...emptyDraft, ...defaults }
}

export function saveStudioDraft(scope: string, draft: StudioDraft) {
  const { type, categoryId, subcategory, productSlug, variantId, quantity, measurementMode, standardSize, unit, minBudget, maxBudget, deliveryDate, occasionDate } = draft
  const design = Object.fromEntries((getStudioCategory(categoryId)?.fields ?? [])
    .filter(({ type }) => ['select', 'multiselect', 'radio', 'checkbox', 'colour', 'number', 'measurement'].includes(type))
    .filter(({ id }) => draft.design[id] !== undefined)
    .map(({ id }) => [id, draft.design[id]]))
  const snapshot: SessionDraft = {
    type, categoryId, subcategory, productSlug, variantId, quantity, design, measurementMode, standardSize, unit,
    minBudget, maxBudget, deliveryDate, occasionDate,
  }
  try {
    sessionStorage.setItem(sessionKey(scope), JSON.stringify(snapshot))
  } catch {
    // The draft remains in memory for the rest of this visit.
  }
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
  const now = new Date()
  return [now.getFullYear(), String(now.getMonth() + 1).padStart(2, '0'), String(now.getDate()).padStart(2, '0')].join('-')
}

export const isQuantityValid = (value: string) => Number.isSafeInteger(Number(value)) && Number(value) >= 1

export function validateStep(step: StepId, draft: StudioDraft, productReady: boolean): StepErrors {
  const errors: StepErrors = {}
  if (step === 'product') {
    if (!draft.type) errors.type = 'Choose a customisation type.'
    if (!getStudioCategory(draft.categoryId)) errors.categoryId = 'Choose a category.'
    if (draft.type === 'existing' && getStudioCategory(draft.categoryId) && !productReady) errors.product = 'Select an available catalogue listing.'
    if (draft.type === 'original' && !draft.productName.trim()) errors.productName = 'Enter a name for your piece.'
    if (!isQuantityValid(draft.quantity)) errors.quantity = 'Enter a whole quantity of 1 or more.'
  }

  if (step === 'design') {
    for (const field of getStudioCategory(draft.categoryId)?.fields ?? []) {
      const value = draft.design[field.id]
      if (field.required && (Array.isArray(value) ? !value.length : !value)) errors[field.id] = `Complete ${field.label.toLowerCase()}.`
      if ((field.type === 'number' || field.type === 'measurement') && value && (!Number.isFinite(Number(value)) || Number(value) < (field.min ?? .01))) {
        errors[field.id] = `Enter a value of ${field.min ?? .01} or more.`
      }
    }
  }

  if (step === 'measurements' && draft.measurementMode === measurementModes[0] && !draft.standardSize) {
    errors.standardSize = 'Choose a standard size.'
  }
  if (step === 'measurements' && draft.measurementMode === measurementModes[1]) {
    const fields = getStudioCategory(draft.categoryId)?.measurements ?? []
    const entered = fields.filter(({ id }) => draft.measurements[id])
    if (!entered.length && !String(draft.measurements.additional ?? '').trim()) errors.measurementMode = 'Enter at least one custom measurement.'
    for (const { id } of entered) {
      const value = Number(draft.measurements[id])
      if (!Number.isFinite(value) || value < .01) errors[id] = 'Enter a measurement greater than zero.'
    }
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
    if (!isQuantityValid(draft.quantity)) errors.quantity = 'Enter a whole quantity of 1 or more.'
    if (!/^[1-9]\d{5}$/.test(draft.pin.trim())) errors.pin = 'Enter a valid 6-digit delivery PIN code.'
    if (!draft.name.trim()) errors.name = 'Enter your name.'
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(draft.email.trim())) errors.email = 'Enter a valid email address.'
    if (!/^(?:\+91)?[6-9]\d{9}$/.test(draft.phone.replace(/[\s()-]/g, ''))) errors.phone = 'Enter a valid 10-digit Indian mobile number, with or without +91.'
  }

  if (step === 'review' && !draft.accepted) errors.accepted = 'Accept the terms to continue.'
  return errors
}

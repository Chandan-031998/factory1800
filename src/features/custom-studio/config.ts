import { fabricLabel } from '../../lib/fabric'

export const studioPath = '/custom-studio'

export const requestTypes = [
  { value: 'existing', label: 'Customise an existing product' },
  { value: 'original', label: 'Create your own design' },
] as const
export type RequestType = (typeof requestTypes)[number]['value']
export type FieldValue = string | string[] | boolean | number
export type FieldValues = Record<string, FieldValue>
export type StudioOption = { value: string; label: string }

export interface StudioField {
  id: string
  label: string
  type: 'text' | 'textarea' | 'number' | 'select' | 'multiselect' | 'radio' | 'checkbox' | 'colour' | 'date' | 'measurement' | 'file'
  options?: readonly StudioOption[]
  hint?: string
  placeholder?: string
  min?: number
  max?: number
  required?: boolean
  defaultValue?: FieldValue
  validation?: { minLength?: number; maxLength?: number; maxSelections?: number; pattern?: string }
  visibility?: { field: string; value: FieldValue }
}

export interface StudioCategory {
  id: string
  label: string
  imagePath?: string | null
  minimumQuantity?: number
  indicativePricePaise?: number | null
  productionDays?: number | null
  subcategories: readonly string[]
  fields: readonly StudioField[]
  measurements?: readonly StudioField[] | null
  catalogue?: { slug: string; label: string } | null
}

export interface StudioConfiguration {
  enabled: boolean
  maxQuantity: number
  maxAttachments: number
  productCategory?: string | null
  productSettings?: { minimumQuantity: number; additionalPricePaise: number | null; productionDays: number | null; instructions: string | null } | null
  categories: StudioCategory[]
}

export const measurementModes = ['Standard size', 'Custom size'] as const
export const standardSizes = ['XS', 'S', 'M', 'L', 'XL', 'XXL', '3XL', 'Other'] as const
export const measurementUnits = ['cm', 'in'] as const
export const selectOptions = (options: readonly string[]) => options.map((value) => ({ value, label: value }))

export function visibleFields(fields: readonly StudioField[], values: FieldValues) {
  return fields.filter(({ visibility }) => {
    if (!visibility) return true
    const controller = fields.find((field) => field.id === visibility.field && !field.visibility && field.type !== 'file')
    return Boolean(controller) && JSON.stringify(values[visibility.field] ?? controller?.defaultValue) === JSON.stringify(visibility.value)
  })
}

export const fieldValue = (field: StudioField, values: FieldValues) => values[field.id] ?? field.defaultValue

export function studioFieldDisplayValue<T>(field: Pick<StudioField, 'id' | 'options'>, value: T): T | string {
  if (field.id !== 'fabric' || typeof value !== 'string') return value
  const label = field.options?.find((option) => option.value === value)?.label ?? value
  return fabricLabel(label)
}

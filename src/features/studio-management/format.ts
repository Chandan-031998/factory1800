import { components, downloadBlob, managementPath } from './api'

const currency = new Intl.NumberFormat('en-IN', { style: 'currency',currency:'INR',minimumFractionDigits:2,maximumFractionDigits:2 })
export const money = (paise: number | undefined | null) => paise == null ? '—' : currency.format(paise / 100)
const dates = new Intl.DateTimeFormat('en-IN', { dateStyle: 'medium', timeZone: 'Asia/Kolkata' })
const timestamps = new Intl.DateTimeFormat('en-IN', { dateStyle: 'medium', timeStyle: 'short', timeZone: 'Asia/Kolkata' })
export const dateLabel = (value?: string | null, time = false) => value ? (time ? timestamps : dates).format(new Date(value)) : '—'
export const requestPath = (id: string) => `${managementPath}/requests/${id}`
export const knownError = (reason: unknown) => reason instanceof Error ? reason.message : 'The operation could not be completed. Please try again.'
export const chargeLabel = (value: typeof components[number]) => ({
  base: 'Base product', fabric: 'Fabric', material: 'Materials', stitching: 'Stitching', embroidery: 'Embroidery',
  customisation: 'Customisation', design: 'Design', packaging: 'Packaging', shipping: 'Shipping', other: 'Additional expense',
})[value]
export const rupees = (value?: number | null) => value == null ? '' : String(value / 100)
export function paise(value: string) {
  const text = value.trim()
  if (!/^\d+(?:\.\d{1,2})?$/.test(text)) throw new Error('Enter an amount with up to two decimal places.')
  const result = Math.round(Number(text) * 100)
  if (!Number.isSafeInteger(result)) throw new Error('The amount exceeds the allowed limit.')
  return result
}
export function budget(min: number | null, max: number | null) {
  return min != null && max != null ? `${money(min)} – ${money(max)}` : min != null ? `From ${money(min)}` : max != null ? `Up to ${money(max)}` : '—'
}
export function todayInIndia() {
  return new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Kolkata', year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date())
}
export function csv(filename: string, rows: unknown[][]) {
  const cell = (value: unknown) => {
    let text = String(value ?? '')
    if (/^\s*[=+@-]/.test(text) || /^[\t\r\n]/.test(text)) text = "'" + text
    return `"${text.replaceAll('"', '""')}"`
  }
  downloadBlob(new Blob(['\ufeff', rows.map((row) => row.map(cell).join(',')).join('\r\n')], { type: 'text/csv;charset=utf-8' }), filename)
}


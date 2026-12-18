const timeZone = 'Asia/Kolkata'
const displayDate = new Intl.DateTimeFormat('en-IN', { timeZone, day: 'numeric', month: 'short', year: 'numeric' })
const inputDate = new Intl.DateTimeFormat('en-CA', { timeZone, year: 'numeric', month: '2-digit', day: '2-digit' })

export function vendorDate(value: string | null) {
  return value ? displayDate.format(new Date(value)) : '—'
}

export function vendorDateInput(value: Date) {
  return inputDate.format(value)
}

export function vendorDateBoundary(day: string, through = false) {
  if (!day) return null
  const start = new Date(`${day}T00:00:00+05:30`)
  return new Date(start.valueOf() + (through ? 86_400_000 : 0)).toISOString()
}

export function vendorMoney(amount: number, currency: string) {
  return /^[A-Z]{3}$/.test(currency)
    ? new Intl.NumberFormat('en-IN', { style: 'currency', currency }).format(amount)
    : new Intl.NumberFormat('en-IN').format(amount)
}

export const fulfilmentLabels: Record<string,string> = {
  new:'Pending vendor acceptance',accepted:'Accepted',processing:'Preparing',
  ready_to_ship:'Ready for pickup',shipped:'Shipped',delivered:'Delivered',
  cancelled:'Cancelled',returned:'Returned',
}

export function vendorPage(value: string | null) {
  const page = Number(value)
  return Number.isInteger(page) && page >= 1 && page <= 100000 ? page : 1
}

export function vendorDocumentState(status: string, expiry: string | null | undefined, today = vendorDateInput(new Date())) {
  return status === 'verified' && expiry && expiry < today ? 'expired' : status
}

export function vendorFileMetadata(mime: string | null | undefined, bytes: string | null | undefined) {
  const size = Number(bytes)
  const label = bytes && Number.isSafeInteger(size) && size > 0
    ? new Intl.NumberFormat('en-IN', { style: 'unit', unit: 'kilobyte', maximumFractionDigits: 1 }).format(Math.max(0.1, size / 1000))
    : null
  return [mime, label].filter(Boolean).join(' · ')
}

const maximumPaise = 9_000_000_000_000n
const grouping = new Intl.NumberFormat('en-IN')

export function parseInvoiceAmount(value: string) {
  const parts = /^(-?)(\d{1,11})(?:\.(\d{1,2}))?$/.exec(value.trim())
  if (!parts) return null
  const amount = BigInt(parts[2]) * 100n + BigInt((parts[3] ?? '').padEnd(2, '0'))
  if (amount > maximumPaise) return null
  return Number(parts[1] ? -amount : amount)
}

export function invoiceAmountInput(paise: number | bigint | null) {
  if (paise === null) return ''
  const amount = BigInt(paise)
  const magnitude = amount < 0n ? -amount : amount
  return `${amount < 0n ? '-' : ''}${magnitude / 100n}.${String(magnitude % 100n).padStart(2, '0')}`
}

export function invoiceMoney(paise: string | number | bigint | null) {
  if (paise === null) return '—'
  const amount = BigInt(paise)
  const magnitude = amount < 0n ? -amount : amount
  return `${amount < 0n ? '-' : ''}₹${grouping.format(magnitude / 100n)}.${String(magnitude % 100n).padStart(2, '0')}`
}

export function invoiceOperationId() {
  if (typeof crypto.randomUUID === 'function') return crypto.randomUUID()
  const bytes = crypto.getRandomValues(new Uint8Array(16))
  bytes[6] = (bytes[6] & 15) | 64
  bytes[8] = (bytes[8] & 63) | 128
  const hex = Array.from(bytes, byte => byte.toString(16).padStart(2, '0')).join('')
  return [hex.slice(0, 8), hex.slice(8, 12), hex.slice(12, 16), hex.slice(16, 20), hex.slice(20)].join('-')
}

import { newRequestId } from '../../../lib/requestId'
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

export const invoiceOperationId = newRequestId

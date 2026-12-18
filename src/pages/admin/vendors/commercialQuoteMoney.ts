import { vendorMoney } from './format'

export function inrToPaise(value: string) {
  const match = /^(\d{1,8})(?:\.(\d{1,2}))?$/.exec(value.trim())
  if (!match) return null
  const paise = Number(match[1]) * 100 + Number((match[2] ?? '').padEnd(2, '0'))
  return paise > 0 && paise <= 2147483647 ? paise : null
}

export function paiseToInput(value: number) {
  return `${Math.floor(value / 100)}.${String(value % 100).padStart(2, '0')}`
}

export function quotationTotal(lines: { unit_price_paise: number; reference_quantity: number }[]) {
  return lines.reduce((sum, line) => sum + line.unit_price_paise * line.reference_quantity, 0)
}

export const supplyMoney = (paise: number) => vendorMoney(paise / 100, 'INR')

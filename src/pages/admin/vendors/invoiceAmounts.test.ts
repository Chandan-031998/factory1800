import { describe, expect, it } from 'vitest'
import { invoiceAmountInput, invoiceMoney, parseInvoiceAmount } from './invoiceAmounts'

describe('supplier invoice paise', () => {
  it('parses exact INR decimals and signed adjustments', () => {
    expect(parseInvoiceAmount('100.05')).toBe(10005)
    expect(parseInvoiceAmount('0.11')).toBe(11)
    expect(parseInvoiceAmount('-0.02')).toBe(-2)
    expect(parseInvoiceAmount('90000000000.00')).toBe(9000000000000)
  })

  it('rejects rounding, separators, invalid syntax and amounts over the contract limit', () => {
    for (const input of ['', '100.005', '1e3', '10,000.00', '90000000000.01']) expect(parseInvoiceAmount(input)).toBeNull()
  })

  it('preserves paise when formatting large dashboard aggregates', () => {
    expect(invoiceAmountInput(-2)).toBe('-0.02')
    expect(invoiceMoney('9007199254740993')).toBe('₹9,00,71,99,25,47,409.93')
    expect(invoiceMoney(29042)).toBe('₹290.42')
  })
})

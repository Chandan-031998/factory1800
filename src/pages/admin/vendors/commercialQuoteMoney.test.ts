import { describe, expect, it } from 'vitest'
import { inrToPaise, paiseToInput, quotationTotal } from './commercialQuoteMoney'

describe('commercial quotation amounts', () => {
  it('parses decimal text as exact integer paise', () => {
    expect(inrToPaise('0.29')).toBe(29)
    expect(inrToPaise('301.1')).toBe(30110)
    expect(paiseToInput(30101)).toBe('301.01')
    expect(inrToPaise('21474836.47')).toBe(2147483647)
  })
  it('rejects zero, additional precision, numeric encodings and overflow', () => {
    for (const input of ['0', '1.001', '2e3', '-1.00', '21474836.48']) expect(inrToPaise(input)).toBeNull()
  })
  it('adds exact indicative amounts within the bounded contract', () => {
    expect(quotationTotal([{ unit_price_paise: 29, reference_quantity: 3 }, { unit_price_paise: 12005, reference_quantity: 1 }])).toBe(12092)
    expect(quotationTotal(Array.from({ length: 50 }, () => ({ unit_price_paise: 2147483647, reference_quantity: 10000 })))).toBe(1073741823500000)
  })
})

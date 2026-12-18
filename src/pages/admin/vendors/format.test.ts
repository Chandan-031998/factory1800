import { describe, expect, it } from 'vitest'
import { vendorDocumentState, vendorFileMetadata, vendorPage } from './format'

describe('Vendor verification display', () => {
  it('keeps a verified file valid through the expiry date', () => {
    expect(vendorDocumentState('verified', '2026-12-18', '2026-12-18')).toBe('verified')
    expect(vendorDocumentState('verified', '2026-12-18', '2026-12-19')).toBe('expired')
    expect(vendorDocumentState('verified', null, '2026-12-19')).toBe('verified')
  })

  it('preserves rejection and pending review when old expiry metadata exists', () => {
    expect(vendorDocumentState('rejected', '2026-12-18', '2026-12-19')).toBe('rejected')
    expect(vendorDocumentState('pending', '2026-12-18', '2026-12-19')).toBe('pending')
  })

  it('only displays file sizes with valid metadata', () => {
    expect(vendorFileMetadata('image/png', '1500')).toBe('image/png · 1.5 kB')
    expect(vendorFileMetadata('image/png', '-1')).toBe('image/png')
    expect(vendorFileMetadata(null, null)).toBe('')
  })

  it('constrains pages to the backend range', () => {
    expect(vendorPage('25')).toBe(25)
    for (const value of [null, '-3', '0', '100001', '1.5', 'abc']) expect(vendorPage(value)).toBe(1)
  })
})

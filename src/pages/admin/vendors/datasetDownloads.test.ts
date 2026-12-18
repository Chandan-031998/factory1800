import { describe, expect, it } from 'vitest'
import { safeFilename } from './datasetDownloads'

describe('dataset download filenames', () => {
  it('keeps the original readable filename and extension', () => {
    expect(safeFilename('Factory jacket – front.png', 'fallback')).toBe('Factory jacket – front.png')
  })

  it('normalizes archive traversal, path separators and control characters', () => {
    expect(safeFilename('../../folder\\photo.png', 'fallback')).toBe('_.._folder_photo.png')
    expect(safeFilename('\u202Eimg.png', 'fallback')).toBe('_img.png')
  })

  it('provides portable names for reserved or empty filenames', () => {
    expect(safeFilename('CON.png', 'fallback')).toBe('_CON.png')
    expect(safeFilename('...', 'fallback')).toBe('fallback')
    expect(safeFilename(null, 'file-id')).toBe('file-id')
  })
})

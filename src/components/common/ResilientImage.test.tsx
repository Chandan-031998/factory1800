// @vitest-environment jsdom
import '@testing-library/jest-dom/vitest'
import { fireEvent, render, screen } from '@testing-library/react'
import { describe, expect, it } from 'vitest'
import { ResilientImage } from './ResilientImage'

describe('ResilientImage', () => {
  it('uses the fallback once when the primary source fails', () => {
    render(<ResilientImage src="https://example.invalid/missing.jpg" fallbackSrc="/images/product-1.jpg" alt="Sarees collection" />)
    const image = screen.getByRole('img', { name: 'Sarees collection' })
    expect(image).toHaveAttribute('src', 'https://example.invalid/missing.jpg')
    fireEvent.error(image)
    expect(image).toHaveAttribute('src', '/images/product-1.jpg')
    fireEvent.load(image)
    expect(image.parentElement).toHaveClass('is-loaded')
  })

  it('stops rendering an image when both sources fail instead of looping', () => {
    render(<ResilientImage src="/missing-primary.jpg" fallbackSrc="/missing-fallback.jpg" alt="Category preview" />)
    const image = screen.getByRole('img', { name: 'Category preview' })
    fireEvent.error(image)
    fireEvent.error(image)
    expect(screen.queryByRole('img', { name: 'Category preview' })).not.toBeInTheDocument()
  })
})

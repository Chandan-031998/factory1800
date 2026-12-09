import { useState } from 'react'
import { Link } from 'react-router-dom'
import { ArrowLeft, ArrowRight } from 'lucide-react'
import { Button } from '../../components/common/Button'
import { ResilientImage } from '../../components/common/ResilientImage'
import { useProducts } from '../../hooks/useCatalog'
import { categoryFallback } from '../../lib/categoryImages'
import { formatPrice } from '../../lib/format'
import type { Product } from '../../types'
import type { StudioCategory } from './config'
import { StudioSelect } from './Fields'

export function ProductPicker({ category, slug, selected, error, onSelect, onOriginal }: {
  category: StudioCategory
  slug: string
  selected?: Product
  error?: string
  onSelect: (product?: Product) => void
  onOriginal: () => void
}) {
  const [page, setPage] = useState(1)
  const catalogue = useProducts({ category: category.catalogue?.slug, page, pageSize: 24 }, Boolean(category.catalogue))
  const products = catalogue.data?.items ?? []
  const options = products.map((product) => ({ label: product.name, value: product.slug }))
  if (slug && !options.some(({ value }) => value === slug)) options.unshift({ value: slug, label: selected?.name ?? 'Selected product' })
  const pageCount = Math.ceil((catalogue.data?.total ?? 0) / 24)

  return <div className="studio-picker studio-wide">
    {category.catalogue && <StudioSelect id="studio-product" label="Existing product" required value={slug} error={error}
      placeholder="Select a piece from the catalogue"
      options={options}
      onChange={(value) => onSelect(products.find((product) => product.slug === value) ?? (selected?.slug === value ? selected : undefined))} />}
    {!category.catalogue && <p id="studio-product">No storefront products are listed in this category. <button type="button" className="text-link" onClick={onOriginal}>Create your own design</button></p>}
    {category.catalogue && catalogue.isPending && <p role="status">Loading catalogue pieces…</p>}
    {catalogue.isError && <p role="alert">The catalogue couldn’t be loaded. <button type="button" className="text-link" onClick={() => void catalogue.refetch()}>Retry</button></p>}
    {catalogue.isSuccess && !products.length && <p>No catalogue pieces are listed here yet. <button type="button" className="text-link" onClick={onOriginal}>Create your own design</button></p>}
    {pageCount > 1 && <div className="studio-picker__pages">
      <Button type="button" variant="text" disabled={page === 1} onClick={() => setPage(page - 1)}><ArrowLeft /> Previous products</Button>
      <small>Page {page} of {pageCount}</small>
      <Button type="button" variant="text" disabled={page >= pageCount} onClick={() => setPage(page + 1)}>Next products <ArrowRight /></Button>
    </div>}
  </div>
}

export function OriginalProduct({ product, category, variantId }: { product: Product; category: StudioCategory; variantId: string }) {
  const variant = product.variants.find(({ id }) => id === variantId)
  const variantDetails = [variant?.colour, variant?.size].filter(Boolean).join(' · ')

  return <section className="studio-original" aria-label="Original product for comparison">
    <ResilientImage src={product.image} fallbackSrc={categoryFallback(category.catalogue?.slug ?? '')} alt={product.name} />
    <div>
      <p>Original product</p>
      <h2>{product.name}</h2>
      <p>{[product.category, product.fabric, variantDetails].filter(Boolean).join(' · ')}</p>
      <p>{formatPrice(variant?.price ?? product.price)} catalogue price</p>
      <Link className="text-link" to={`/products/${product.slug}`} target="_blank" rel="noopener">View product <span className="sr-only">(opens in a new tab)</span><ArrowRight aria-hidden="true" /></Link>
    </div>
  </section>
}

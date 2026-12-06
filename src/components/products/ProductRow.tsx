import type { Product } from '../../types'
import { ProductCard } from './ProductCard'
import { SectionHeading } from '../common/SectionHeading'
import { Button } from '../common/Button'

export function ProductRow({ title, copy, products }: { title: string; copy?: string; products: Product[] }) {
  if (!products.length) return null
  return <section className="section shell"><SectionHeading title={title} copy={copy} /><div className="product-row">{products.slice(0, 4).map((p) => <ProductCard product={p} key={p.id} />)}</div><div className="section-action"><Button to="/products" variant="outline">View the collection</Button></div></section>
}

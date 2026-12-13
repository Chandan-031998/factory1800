import { X, ShoppingBag } from 'lucide-react'
import { Link } from 'react-router-dom'
import type { Product } from '../../types'
import { formatPrice } from '../../lib/format'
import { useShopStore } from '../../store/useShopStore'

export function ProductQuickView({ product, onClose }: { product: Product | null; onClose: () => void }) {
  const add = useShopStore((state) => state.addToCart)
  if (!product) return null
  return <div className="modal" role="dialog" aria-modal="true" aria-label={`Quick view ${product.name}`}><button className="scrim" aria-label="Close quick view" onClick={onClose} /><div className="quick-view-panel"><button className="icon-button quick-view-panel__close" onClick={onClose} aria-label="Close"><X /></button><img src={product.image} alt={product.name} /><div><span>{product.collection}</span><h2>{product.name}</h2>{product.sponsored && <p><strong>Sponsored</strong></p>}<p>{product.description}</p><strong>{formatPrice(product.price)}</strong><div className="swatches">{product.colours.map((colour) => <i key={colour} style={{ background: colour }} />)}</div><button className="button button--primary" onClick={() => add({ productId: product.id, variantId: product.variantId, quantity: 1, colour: product.colour, size: product.sizes[0] ?? '' })}><ShoppingBag /> Add to bag</button><Link to={`/products/${product.slug}`} onClick={onClose}>View full details</Link></div></div></div>
}

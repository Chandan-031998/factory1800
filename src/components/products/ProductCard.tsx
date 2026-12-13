import { ResponsiveSources } from '../../features/seo/images'
import { Heart, Eye } from 'lucide-react'
import { Link } from 'react-router-dom'
import type { Product } from '../../types'
import { formatPrice } from '../../lib/format'
import { useShopStore } from '../../store/useShopStore'

export function ProductCard({ product, onQuickView }: { product: Product; onQuickView?: (product: Product) => void }) {
  const wishlist = useShopStore((s) => s.wishlist)
  const toggleWishlist = useShopStore((s) => s.toggleWishlist)
  const saved = wishlist.includes(product.id)
  return <article className="product-card" data-product-id={product.id}>
    <div className="product-card__media">
      <Link to={`/products/${product.slug}`} aria-label={product.name}><picture><ResponsiveSources source={product.image} sizes="(max-width: 760px) 48vw, (max-width: 1024px) 32vw, 25vw"/><img src={product.image} width={640} height={800} alt={`${product.name} in ${product.colour}`} loading="lazy" /></picture><picture><ResponsiveSources source={product.alternateImage} sizes="(max-width: 760px) 48vw, 25vw"/><img className="product-card__alternate" src={product.alternateImage} width={640} height={800} alt="" loading="lazy" /></picture></Link>
      <button className={`wishlist-button ${saved ? 'is-saved' : ''}`} onClick={() => toggleWishlist(product.id)} aria-label={saved ? `Remove ${product.name} from wishlist` : `Save ${product.name}`}><Heart fill={saved ? 'currentColor' : 'none'} /></button>
      {product.isNew && <span className="product-label">New</span>}
      {onQuickView&&<button className="quick-view" onClick={() => onQuickView(product)}><Eye /> Quick view</button>}
    </div>
    <div className="product-card__info"><div><Link to={`/products/${product.slug}`}>{product.name}</Link><p>{product.fabric}</p>{product.sponsored && <p><strong>Sponsored</strong></p>}</div><div className="price"><strong>{formatPrice(product.price)}</strong>{product.originalPrice !== undefined && <span>Prior price <del>{formatPrice(product.originalPrice)}</del></span>}</div><div className="swatches" role="img" aria-label={`Colours for ${product.name}`}>{product.colours.map((colour) => <i key={colour} style={{ background: colour }} />)}</div></div>
  </article>
}

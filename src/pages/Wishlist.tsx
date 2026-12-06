import { Heart } from 'lucide-react'
import { Link } from 'react-router-dom'
import { ProductCard } from '../components/products/ProductCard'
import { useShopStore } from '../store/useShopStore'
import { usePageMeta } from '../hooks/usePageMeta'
import { useProductsByIds } from '../hooks/useCatalog'

export default function Wishlist() {
  usePageMeta('Wishlist', 'Your saved factory1800 pieces.')
  const ids = useShopStore((state) => state.wishlist),add=useShopStore((state)=>state.addToCart),remove=useShopStore((state)=>state.toggleWishlist)
  const query = useProductsByIds(ids)
  if (query.isError) return <div className="page-shell empty-state"><h1>We couldn’t load your saved pieces.</h1><button className="button button--outline" onClick={() => void query.refetch()}>Retry</button></div>
  const saved = query.data ?? []
  return <div className="page-shell"><header className="simple-page-header"><span>Your edit</span><h1>Saved pieces</h1><p>Pieces to return to, compare and coordinate. Signed-in wishlists stay in sync across devices.</p></header>{query.isLoading ? <div className="product-skeleton"><span /><i /><i /></div> : saved.length ? <div className="product-grid wishlist-grid">{saved.map((product) => <div key={product.id}><ProductCard product={product}/><button className="button button--outline" disabled={!product.available} onClick={()=>{add({productId:product.id,variantId:product.variantId,quantity:1,colour:product.colour,size:product.sizes[0]??''});remove(product.id)}}>{product.available?'Move to bag':'Unavailable'}</button></div>)}</div> : <div className="empty-state"><Heart /><h2>No saved pieces yet</h2><p>Use the heart on any product to keep it here.</p><Link className="button button--primary" to="/products">Explore the collection</Link></div>}</div>
}

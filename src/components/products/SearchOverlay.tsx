import { useEffect, useState } from 'react'
import { X, Search } from 'lucide-react'
import { Link } from 'react-router-dom'
import { formatPrice } from '../../lib/format'
import { BrandLogo } from '../BrandLogo'
import { useProducts } from '../../hooks/useCatalog'

export function SearchOverlay({ open, onClose }: { open: boolean; onClose: () => void }) {
  const [query, setQuery] = useState(''), [debounced, setDebounced] = useState('')
  useEffect(() => { const timer = window.setTimeout(() => setDebounced(query.trim()), 250); return () => window.clearTimeout(timer) }, [query])
  const results = useProducts({ query: debounced, pageSize: 6 }, open && debounced.length > 1)
  const items = results.data?.items ?? []
  return <div className={`search-overlay ${open ? 'is-open' : ''}`} aria-hidden={!open} inert={!open} role="dialog" aria-modal="true" aria-label="Product search"><div className="search-overlay__inner shell"><header><BrandLogo /><button className="icon-button" onClick={onClose} aria-label="Close search"><X /></button></header><label htmlFor="global-search">What are you looking for?</label><div className="search-field"><Search /><input autoFocus={open} id="global-search" value={query} onChange={(event) => setQuery(event.target.value)} placeholder="Try “green silk saree”" /></div>{query.length < 2 ? <div className="search-suggestions"><h2>Popular searches</h2>{['Wedding sarees', 'Organza', 'Temple jewellery', 'Blouses under ₹2,999'].map((item) => <button key={item} onClick={() => setQuery(item)}>{item}</button>)}</div> : results.isError ? <div className="empty-state"><h2>Search is unavailable</h2><button className="button button--outline" onClick={() => void results.refetch()}>Retry</button></div> : items.length ? <div className="search-results"><p>{results.data?.total} matching pieces</p>{items.map((product) => <Link onClick={onClose} to={`/products/${product.slug}`} key={product.id}><img src={product.image} alt="" /><span><strong>{product.name}</strong><small>{product.sponsored ? `Sponsored · ${product.fabric}` : product.fabric}</small></span><em>{formatPrice(product.price)}</em></Link>)}<Link className="button button--outline" onClick={onClose} to={`/search?q=${encodeURIComponent(query)}`}>View all results</Link></div> : debounced.length > 1 && !results.isFetching ? <div className="empty-state"><h2>No pieces found</h2><p>Try a fabric, colour, occasion or a simpler phrase.</p></div> : null}</div></div>
}

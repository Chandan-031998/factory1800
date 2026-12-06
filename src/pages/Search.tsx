import { useState } from 'react'
import { useSearchParams } from 'react-router-dom'
import { Search as SearchIcon } from 'lucide-react'
import { ProductCard } from '../components/products/ProductCard'
import { usePageMeta } from '../hooks/usePageMeta'
import { useProducts } from '../hooks/useCatalog'

export default function Search() {
  const [params, setParams] = useSearchParams(), initial = params.get('q') ?? '', [query, setQuery] = useState(initial)
  const results = useProducts({ query: initial, pageSize: 48 }, initial.trim().length > 0)
  usePageMeta('Search', 'Search the factory1800 catalogue by name, fabric, colour or occasion.')
  return <div className="page-shell search-page"><header className="simple-page-header"><h1>Find your piece</h1><form onSubmit={(event) => { event.preventDefault(); setParams({ q: query }) }}><SearchIcon /><input value={query} onChange={(event) => setQuery(event.target.value)} placeholder="Search by product, colour, fabric or occasion" /><button>Search</button></form></header>{initial ? results.isError ? <div className="empty-state"><h2>Search is unavailable.</h2><button className="button button--outline" onClick={() => void results.refetch()}>Retry</button></div> : <><p>{results.data?.total ?? 0} results for “{initial}”</p><div className="product-grid">{(results.data?.items ?? []).map((product) => <ProductCard key={product.id} product={product} />)}</div></> : <div className="search-prompts">{['Red silk saree', 'Wedding under ₹5,000', 'Green cotton saree', 'Temple jewellery'].map((item) => <button onClick={() => { setQuery(item); setParams({ q: item }) }} key={item}>{item}</button>)}</div>}</div>
}

import { collectionQuery } from '../features/seo/collection-query.mjs'
import { Breadcrumbs } from '../features/seo/Breadcrumbs'
import { categoryPath, pathMeta } from '../features/seo/metadata.mjs'
import { useState } from 'react'
import { useLocation, useParams, useSearchParams } from 'react-router-dom'
import { SlidersHorizontal, X } from 'lucide-react'
import type { Category, Product } from '../types'
import { ProductCard } from '../components/products/ProductCard'
import { ProductQuickView } from '../components/products/ProductQuickView'
import { usePageMeta } from '../hooks/usePageMeta'
import { useProducts } from '../hooks/useCatalog'
import { useQuery } from '@tanstack/react-query'
import { categoryService } from '../services/category'
import { fabricLabel } from '../lib/fabric'

const routeCategories:Record<string,Category|undefined>={'/sarees':'Sarees','/blouses':'Blouses','/jewellery':'Jewellery','/accessories':'Accessories','/saree-essentials':'Saree Essentials'}
export default function Catalog(){
  const {pathname}=useLocation();const [searchParams,setParams]=useSearchParams();const [filtersOpen,setFiltersOpen]=useState(false);const [quickProduct,setQuickProduct]=useState<Product|null>(null)
  const params = new URLSearchParams(searchParams)
  const fabric = params.get('fabric')
  if (fabric) params.set('fabric', fabricLabel(fabric))
  const { categorySlug } = useParams()
  const category=routeCategories[pathname],isNew=pathname==='/new-arrivals',isBest=pathname==='/bestsellers'
  const categories = useQuery({ queryKey:['public-categories'],queryFn:categoryService.list, enabled:Boolean(categorySlug),retry:false })
  const dynamic = categories.data?.find(item => item.slug === categorySlug)
  const title=dynamic?.name??category??(isNew?'New Arrivals':isBest?'Bestsellers':pathname==='/occasion'?'Shop by Occasion':pathname==='/fabric'?'Shop by Fabric':'The Collection')
  const options = collectionQuery(pathname,params)
  const page = options.page ?? 1
  const catalogue = useProducts(options)
  const filterOptions=useQuery({queryKey:['catalog-filter-options'],queryFn:async()=>{const[fabrics,occasions,colours]=await Promise.all([categoryService.fabrics(),categoryService.occasions(),categoryService.colours()]);return{fabrics:fabrics.map((item)=>String(item.name)),occasions:occasions.map((item)=>String(item.name)),colours:colours.map((item)=>String(item.name))}},staleTime:300_000})
  const items=catalogue.data?.items??[],total=catalogue.data?.total??0,pages=Math.ceil(total/24)
  const description = pathMeta(pathname)?.[2] ?? `Explore ${title.toLowerCase()} at Factory1800 and find coordinated styling options.`
  const breadcrumbs = [{name:'Home',path:'/'},{name:title,path:pathname}]
  usePageMeta(title,description,{ category:true, breadcrumbs, items, ready:!catalogue.isPending && (!categorySlug || !categories.isPending),
    noindex:Boolean(categorySlug && (!dynamic || categoryPath(categorySlug) !== pathname)) || [...params.keys()].some(key => !/^(utm_.+|gclid|fbclid)$/.test(key)) })
  const setFilter=(key:string,value:string)=>{const next=new URLSearchParams(params);if(value)next.set(key,value);else next.delete(key);if(key!=='page')next.delete('page');setParams(next)}
  const active=[...params.entries()].filter(([key])=>key!=='sort'&&key!=='page')
  return <div className="catalog-page"><header className="collection-hero"><Breadcrumbs items={breadcrumbs}/><span>Factory1800 Collection</span><h1>{title}</h1><p>{description}</p></header><div className="catalog-toolbar shell"><div>{catalogue.data && <p>{total} {total === 1 ? 'piece' : 'pieces'}</p>}<button className="filter-trigger mobile-only" onClick={()=>setFiltersOpen(true)}><SlidersHorizontal/> Filters</button></div><label>Sort by <select value={params.get('sort')??'recommended'} onChange={(e)=>setFilter('sort',e.target.value)}><option value="recommended">Recommended</option><option value="new">New arrivals</option><option value="low">Price: Low to High</option><option value="high">Price: High to Low</option></select></label></div>{active.length>0&&<div className="active-filters shell">{active.map(([key,value])=><button key={key} onClick={()=>setFilter(key,'')}>{value}<X/></button>)}<button onClick={()=>setParams({})}>Clear all</button></div>}<div className="catalog-layout shell"><Filters className={filtersOpen?'is-open':''} params={params} setFilter={setFilter} onClose={()=>setFiltersOpen(false)} options={filterOptions.data}/><section className="product-grid" aria-live="polite" aria-busy={catalogue.isPending}>{catalogue.isLoading?<CatalogSkeleton/>:catalogue.isError&&!catalogue.data?<LoadError retry={()=>void catalogue.refetch()}/>:items.length?items.map((product)=><ProductCard key={product.id} product={product} onQuickView={setQuickProduct}/>):<div className="empty-state product-grid__empty"><h2>No pieces match those filters.</h2><p>Remove a filter or explore the full collection.</p><button className="button button--outline" onClick={()=>setParams({})}>Clear filters</button></div>}</section></div>{pages>1&&<div className="catalog-pagination shell"><button disabled={page<=1} onClick={()=>setFilter('page',String(page-1))}>Previous</button><span>Page {page} of {pages}</span><button disabled={page>=pages} onClick={()=>setFilter('page',String(page+1))}>Next</button></div>}<ProductQuickView product={quickProduct} onClose={()=>setQuickProduct(null)}/></div>
}
function LoadError({retry}:{retry:()=>void}){return <div className="empty-state product-grid__empty"><h2>We couldn’t load the collection.</h2><p>Check your connection and try again.</p><button className="button button--outline" onClick={retry}>Retry</button></div>}
function CatalogSkeleton(){return <>{Array.from({length:8},(_,index)=><div className="product-skeleton" key={index}><span/><i/><i/></div>)}</>}
function Filters({className,params,setFilter,onClose,options}:{className:string;params:URLSearchParams;setFilter:(key:string,value:string)=>void;onClose:()=>void;options?:{fabrics:string[];occasions:string[];colours:string[]}}){const groups=[['fabric','Fabric',options?.fabrics??[]],['occasion','Occasion',options?.occasions??[]],['colour','Colour',options?.colours??[]],['maxPrice','Price',['999','1999','2999','4999','9999']]] as const;return <aside className={`filters ${className}`}><header><h2>Filter</h2><button className="icon-button mobile-only" onClick={onClose} aria-label="Close filters"><X/></button></header>{groups.map(([key,label,values])=><details open key={key}><summary>{label}</summary><div>{values.map((value)=><label key={value}><input type="radio" name={key} checked={params.get(key)===value} onChange={()=>setFilter(key,value)}/>{key==='maxPrice'?`Under ₹${Number(value).toLocaleString('en-IN')}`:value}</label>)}</div></details>)}<button className="button button--primary mobile-only" onClick={onClose}>View results</button></aside>}

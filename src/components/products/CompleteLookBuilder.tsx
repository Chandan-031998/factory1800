import { useMemo, useState } from 'react'
import { Check, Plus } from 'lucide-react'
import { formatPrice } from '../../lib/format'
import { useProducts, useProductsByIds } from '../../hooks/useCatalog'
import { useShopStore } from '../../store/useShopStore'
import { useQuery } from '@tanstack/react-query'
import { bundleService } from '../../services/bundle'
import { ResilientImage } from '../common/ResilientImage'

export function CompleteLookBuilder({ compact = false, baseId }: { compact?: boolean; baseId?: string }) {
  const fallback = useProducts({ category: 'sarees', pageSize: 1 })
  const explicit = useProductsByIds(baseId ? [baseId] : [])
  const base = baseId ? explicit.data?.[0] : fallback.data?.items[0]
  const bundle=useQuery({queryKey:['bundle',base?.id],queryFn:()=>bundleService.forProduct(base!.id),enabled:Boolean(base?.id)})
  const ids = base ? (bundle.data?.items.length?[...new Set(bundle.data.items.map((item)=>item.product_id))]:[base.id, ...base.matchingIds]) : []
  const look = useProductsByIds(ids)
  const options = useMemo(() => look.data ?? (base ? [base] : []), [look.data, base])
  const defaults = useMemo(() => options.slice(0, compact ? 5 : 8).map((product) => product.id), [options, compact])
  const [chosen, setChosen] = useState<string[] | null>(null)
  const [chosenVariants,setChosenVariants]=useState<Record<string,string>>({})
  const selected = chosen ?? defaults
  const addMany = useShopStore((state) => state.addManyToCart)
  const setBundleId=useShopStore((state)=>state.setBundleId)
  const selectedVariant=(product:typeof options[number])=>product.variants.find((variant)=>variant.id===chosenVariants[product.id]&&variant.available)??product.variants.find((variant)=>variant.available)
  const total = useMemo(() => options.filter((product) => selected.includes(product.id)).reduce((sum, product) => sum +(product.variants.find((variant)=>variant.id===chosenVariants[product.id]&&variant.available)?.price??product.variants.find((variant)=>variant.available)?.price??product.price), 0), [options, selected,chosenVariants])
  const toggle = (id: string) => setChosen((current) => { const value=current??defaults;return value.includes(id) ? value.filter((item) => item !== id) : [...value, id] })
  if (fallback.isError || explicit.isError || look.isError || bundle.isError) return <div className="empty-state"><p>We couldn’t load this coordinated look.</p></div>
  if (!base) return fallback.isPending || explicit.isPending ? <div className="product-skeleton"><span /><i /><i /></div> : null
  return <div className={`look-builder ${compact ? 'look-builder--compact' : ''}`}><div className="look-builder__hero"><ResilientImage src="/images/look.webp" fallbackSrc="/images/editorial.webp" alt="Coordinated factory1800 saree outfit" /><div><span>{bundle.data?.name??'Curated look'}</span><h3>Made to<br />belong together</h3><p>{bundle.data?.description??'Begin with the drape, then choose every detail that feels like you.'}</p></div></div><div className="look-builder__choices">{options.slice(0,compact?5:8).map((product,index)=>{const active=selected.includes(product.id),variant=selectedVariant(product);return <article key={product.id} className={active?'is-selected':''}><button onClick={()=>toggle(product.id)} disabled={!product.available}><span className="look-check">{active?<Check/>:<Plus/>}</span><ResilientImage src={product.image} fallbackSrc={`/images/product-${(index % 8) + 1}.webp`} alt={product.name}/><span><strong>{product.name}</strong><small>{variant?formatPrice(variant.price):'Unavailable'}</small></span></button>{product.variants.filter((item)=>item.available).length>1&&<select aria-label={`Variant for ${product.name}`} value={variant?.id??''} onChange={(event)=>setChosenVariants((current)=>({...current,[product.id]:event.target.value}))}>{product.variants.filter((item)=>item.available).map((item)=><option value={item.id} key={item.id}>{item.title??[item.colour,item.size].filter(Boolean).join(' · ')??item.sku}</option>)}</select>}</article>})}</div><div className="look-builder__total"><span><small>{selected.length} pieces selected · discount validated in bag</small><strong>{formatPrice(total)}</strong></span><button className="button button--primary" disabled={!selected.length||options.some((product)=>selected.includes(product.id)&&!selectedVariant(product))} onClick={()=>{addMany(options.filter((product)=>selected.includes(product.id)).map((product)=>{const variant=selectedVariant(product)!;return{productId:product.id,variantId:variant.id,quantity:1,colour:variant.colour??product.colour,size:variant.size??''}}));setBundleId(bundle.data?.id??null)}}>Add selected look to bag</button></div></div>
}

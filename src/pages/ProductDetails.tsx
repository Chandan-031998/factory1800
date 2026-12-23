import { Breadcrumbs } from '../features/seo/Breadcrumbs'
import { categoryPath, config, productDescription } from '../features/seo/metadata.mjs'
import { useEffect, useState } from 'react'
import { Link, useLocation, useParams } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import { Heart, Minus, Plus, Share2, ShoppingBag, Truck, RotateCcw, ZoomIn } from 'lucide-react'
import { formatPrice } from '../lib/format'
import { useShopStore } from '../store/useShopStore'
import { ProductRow } from '../components/products/ProductRow'
import { CompleteLookBuilder } from '../components/products/CompleteLookBuilder'
import { usePageMeta } from '../hooks/usePageMeta'
import { useProduct, useProducts } from '../hooks/useCatalog'
import { profileService } from '../services/profile'
import { useAuth } from '../context/AuthContext'
import { Button } from '../components/common/Button'
import { studioPath } from '../features/custom-studio/config'
import { useStudioConfiguration } from '../features/custom-studio/api'
import { richTextSummary, sanitizeRichText } from '../lib/richText'
import { cashfree } from '../services/cashfree'
import { formatDeliveryWindow, isTodayDelivery, sameDay } from '../services/sameDay'

export default function ProductDetails() {
  const { slug = '' } = useParams()
  const query = useProduct(slug)
  const { user } = useAuth()
  const product = query.data
  const studioConfiguration = useStudioConfiguration(product?.id)
  const relatedQuery = useProducts({ category: product?.category.toLowerCase().replaceAll(' ', '-'), pageSize: 5 })
  const [quantity, setQuantity] = useState(1), [colour, setColour] = useState(''), [size, setSize] = useState(''), [zoom, setZoom] = useState(false), [activeImage, setActiveImage] = useState('')
  const { addToCart, toggleWishlist, wishlist, addRecentlyViewed } = useShopStore()
  const breadcrumbs = product ? [
    { name:'Home',path:'/' }, { name:product.category,path:categoryPath(product.category) },
    { name:product.name,path:`/products/${product.slug}` },
  ] : undefined
  usePageMeta(product?.name ?? 'Product', product ? product.seoDescription || productDescription(product) : 'Discover the Factory1800 collection.', {
    product, breadcrumbs, type:'product', image:product?.images?.[0], ready:!query.isPending,
    noindex:!product, exactTitle:product?.seoTitle ? `${product.seoTitle.replace(/\s*\|\s*Factory1800$/i,'')} | ${config.brand}` : undefined,
  })
  const productId = product?.id
  useEffect(() => { if (productId) { addRecentlyViewed(productId); if (user) void profileService.recordView(productId) } }, [productId, user, addRecentlyViewed])
  if (query.isLoading) return <div className="page-shell"><div className="product-skeleton"><span /><i /><i /></div></div>
  if (query.isError && !product) return <div className="page-shell empty-state"><h1>We couldn’t load this piece.</h1><p>Check your connection and try again.</p><button className="button button--outline" onClick={() => void query.refetch()}>Retry</button></div>
  if (!product) return <div className="page-shell empty-state"><h1>Piece not found</h1><p>This item may no longer be published.</p></div>
  const related = (relatedQuery.data?.items ?? []).filter((item) => item.id !== product.id).slice(0, 4)
  const fallback=product.variants.find(entry=>entry.available)??product.variants[0]
  const selectedColour=colour||fallback?.colourHex||''
  const choices=product.variants.filter(entry=>!selectedColour||entry.colourHex===selectedColour)
  const selectedSize=size||(choices.find(entry=>entry.available)??choices[0])?.size||''
  const selectedVariant=choices.find(entry=>!selectedSize||entry.size===selectedSize)
  const variant=selectedVariant?.available?selectedVariant:undefined
  const studioSearch = new URLSearchParams({ product: product.slug })
  if (variant) studioSearch.set('variant', variant.id)
  const add=()=>{if(variant)addToCart({productId:product.id,variantId:variant.id,quantity,colour:variant.colour??selectedColour,size:variant.size??selectedSize})}
  const safeDescription = sanitizeRichText(product.description)
  const summary = richTextSummary(product.description)
  const matchingImages=product.gallery?.filter(image=>image.variantId===selectedVariant?.id)??[]
  const sharedImages=product.gallery?.filter(image=>image.variantId===null)??[]
  const gallery=[...matchingImages,...sharedImages]
  const galleryImages=gallery.length?gallery.map(image=>image.url):product.images?.length?product.images:[product.image,product.alternateImage]
  const displayedImage=galleryImages.includes(activeImage)?activeImage:galleryImages[0]
  const displayedAlt=gallery.find(image=>image.url===displayedImage)?.alt||product.name
  return <>
    <div className="pdp shell">
      <div className="pdp-gallery">
        <button className="pdp-main-image" onClick={() => setZoom(true)}>
          <img src={displayedImage} alt={displayedAlt} width={640} height={800} fetchPriority="high" />
          <span><ZoomIn /> Enlarge</span>
        </button>
        {galleryImages.length > 1 && <div className="pdp-thumbs">{galleryImages.map((image, index) => <button key={`${image}-${index}`} className={displayedImage === image ? 'is-selected' : ''} aria-label={`Show ${product.name} view ${index + 1}`} aria-pressed={displayedImage === image} onClick={() => setActiveImage(image)}><img src={image} alt="" width={96} height={120} loading="lazy" /></button>)}</div>}
      </div>
      <div className="pdp-info">
        {breadcrumbs && <Breadcrumbs items={breadcrumbs}/>}
        <h1>{product.name}</h1>
        <p className="pdp-sku">{variant?.sku??product.externalId} · {variant ? 'Ready to add' : 'Currently unavailable'}</p>
        {product.sponsored && <p><strong>Sponsored</strong></p>}
        <div className="pdp-price"><strong>{formatPrice(selectedVariant?.price??product.price)}</strong>{(selectedVariant ? selectedVariant.originalPrice : product.originalPrice) !== undefined && <span>Prior price <del>{formatPrice((selectedVariant ? selectedVariant.originalPrice : product.originalPrice)!)}</del></span>}</div>
        {product.countryOfOrigin && <p>Country of origin {product.countryOfOrigin}</p>}
        {product.importerName && <p className="business-copy">Importer {product.importerName}{product.importerDetails && <><br/>{product.importerDetails}</>}</p>}
        {summary && <p className="pdp-summary">{summary}</p>}
        {product.colours.length > 0 && <fieldset><legend>Colour</legend><div className="colour-options">{product.colours.map((value) => <button key={value} style={{ background: value }} className={selectedColour === value ? 'is-selected' : ''} onClick={() => {setColour(value);setSize('');setActiveImage('')}} aria-label={`Select ${value}`} />)}</div></fieldset>}
        {product.sizes.length > 0 && <fieldset><legend>Size</legend><div className="size-options">{[...new Set(product.variants.filter((entry)=>!selectedColour||entry.colourHex===selectedColour).map((entry)=>entry.size).filter((value):value is string=>Boolean(value)))].map((value) => <button key={value} disabled={!choices.some((entry)=>entry.size===value&&entry.available)} className={selectedSize === value ? 'is-selected' : ''} onClick={() => {setSize(value);setActiveImage('')}}>{value}</button>)}</div></fieldset>}
        <div className="pdp-actions"><div className="quantity"><button onClick={() => setQuantity(Math.max(1, quantity - 1))} aria-label="Decrease quantity"><Minus /></button><span>{quantity}</span><button onClick={() => setQuantity(quantity + 1)} aria-label="Increase quantity"><Plus /></button></div><button className="button button--primary" disabled={!variant} onClick={add}><ShoppingBag /> {variant ? 'Add to bag' : 'Unavailable'}</button><button className={`icon-button pdp-wish ${wishlist.includes(product.id) ? 'is-saved' : ''}`} onClick={() => toggleWishlist(product.id)} aria-label="Toggle wishlist"><Heart fill={wishlist.includes(product.id) ? 'currentColor' : 'none'} /></button></div>
        <button className="button button--outline pdp-buy" disabled={!variant} onClick={add}>Buy now</button>
        {studioConfiguration.data?.enabled && studioConfiguration.data.productCategory && <Button className="pdp-customise" variant="outline" to={`${studioPath}/customise?${studioSearch}`}>Customise This Product</Button>}
        <div className="pdp-service"><div><Truck /><div><strong>Delivery estimate</strong><ProductDeliveryEstimate key={variant?.id} variantId={variant?.id} quantity={quantity}/></div></div><div><RotateCcw /><span><strong>Returns & exchanges</strong>Eligible purchases can be requested from your account.</span></div></div>
        <div className="pdp-accordions">
          <details open><summary>Product details</summary><p>Fabric: {product.fabric}{(variant?.colour??product.colour) && <><br />Colour: {variant?.colour??product.colour}</>}{product.occasion && <><br />Occasion: {product.occasion}</>}{product.collection && <><br />Collection: {product.collection}</>}</p></details>
          {safeDescription && <details><summary>Description</summary><div className="pdp-richtext" dangerouslySetInnerHTML={{__html:safeDescription}} /></details>}
          <details><summary>Care</summary><p>{product.care}</p></details>
        </div>
        <button className="share-link" onClick={() => navigator.clipboard?.writeText(config.origin + '/products/' + product.slug)}><Share2 /> Share this piece</button>
      </div>
    </div>
    {product.category === 'Sarees' && <section className="section shell"><h2 className="display-title">Complete this look</h2><CompleteLookBuilder baseId={product.id} /></section>}
    <ProductRow title="You may also love" products={related} />
    {zoom && <div className="image-zoom" role="dialog" aria-modal="true"><button onClick={() => setZoom(false)} aria-label="Close enlarged image">×</button><img src={displayedImage} alt={displayedAlt} width={640} height={800} fetchPriority="high" /></div>}
    <div className="sticky-mobile-cart"><span><strong>{product.name}</strong>{formatPrice(selectedVariant?.price??product.price)}</span><button onClick={add} disabled={!variant}>Add to bag</button></div>
  </>
}

function ProductDeliveryEstimate({variantId,quantity}:{variantId?:string;quantity:number}) {
  const {user}=useAuth()
  const {pathname}=useLocation()
  const [pin,setPin]=useState('')
  const query=useQuery({
    queryKey:['product-delivery-estimate',user?.id,variantId,quantity,pin],
    queryFn:async()=>{
      const payment=await cashfree.capabilities()
      return payment.online?sameDay.estimate(variantId!,quantity,pin):null
    },
    enabled:Boolean(user&&variantId&&/^[1-9]\d{5}$/.test(pin)),retry:false,refetchInterval:30_000,
  })
  if(!variantId)return <p>Choose an available variant to check delivery.</p>
  if(!user)return <p><Link to="/login" state={{from:pathname}}>Sign in</Link> to check a local delivery window.</p>
  return <form className="pdp-delivery-form" onSubmit={event=>{
    event.preventDefault()
    const postalCode=String(new FormData(event.currentTarget).get('pin')??'').trim()
    if(postalCode===pin)void query.refetch()
    else setPin(postalCode)
  }}>
    <label className="field">Delivery PIN code <input name="pin" inputMode="numeric" autoComplete="postal-code" maxLength={6} pattern="[1-9][0-9]{5}" required
      onChange={()=>{if(pin)setPin('')}}/></label>
    <button type="submit" className="button button--outline">Check delivery</button>
    {pin&&<p role="status">{query.isFetching?'Checking delivery…':query.data
      ? `${isTodayDelivery(query.data)?'Same-day estimate':'Next available estimate'} · ${formatDeliveryWindow(query.data)}. Confirm at checkout.`
      : 'Check delivery options at checkout.'}</p>}
  </form>
}

import { useEffect, useState } from 'react'
import { useParams } from 'react-router-dom'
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

export default function ProductDetails() {
  const { slug = '' } = useParams()
  const query = useProduct(slug)
  const { user } = useAuth()
  const product = query.data
  const studioConfiguration = useStudioConfiguration(product?.id)
  const relatedQuery = useProducts({ category: product?.category.toLowerCase().replaceAll(' ', '-'), pageSize: 5 })
  const [quantity, setQuantity] = useState(1), [colour, setColour] = useState(''), [size, setSize] = useState(''), [zoom, setZoom] = useState(false), [activeImage, setActiveImage] = useState('')
  const { addToCart, toggleWishlist, wishlist, addRecentlyViewed } = useShopStore()
  const productSchema=product?[{
    '@context':'https://schema.org','@type':'Product',name:product.name,description:product.description,
    sku:product.variants[0]?.sku??product.externalId,image:[product.image,product.alternateImage].filter(Boolean),
    offers:{'@type':'Offer',priceCurrency:'INR',price:product.price,availability:product.available?'https://schema.org/InStock':'https://schema.org/OutOfStock',url:window.location.href},
  },{
    '@context':'https://schema.org','@type':'BreadcrumbList',itemListElement:[
      {'@type':'ListItem',position:1,name:'Home',item:window.location.origin},
      {'@type':'ListItem',position:2,name:product.category,item:`${window.location.origin}/${product.category.toLowerCase().replaceAll(' ','-')}`},
      {'@type':'ListItem',position:3,name:product.name,item:window.location.href},
    ],
  }]:undefined
  usePageMeta(product?.name ?? 'Product', product?.description ?? 'factory1800 product details',{structuredData:productSchema})
  useEffect(() => { if (product) { addRecentlyViewed(product.id); if (user) void profileService.recordView(product.id) } }, [product, user, addRecentlyViewed])
  if (query.isLoading) return <div className="page-shell"><div className="product-skeleton"><span /><i /><i /></div></div>
  if (query.isError) return <div className="page-shell empty-state"><h1>We couldn’t load this piece.</h1><p>Check your connection and try again.</p><button className="button button--outline" onClick={() => void query.refetch()}>Retry</button></div>
  if (!product) return <div className="page-shell empty-state"><h1>Piece not found</h1><p>This item may no longer be published.</p></div>
  const related = (relatedQuery.data?.items ?? []).filter((item) => item.id !== product.id).slice(0, 4)
  const selectedColour=colour||product.variants.find((variant)=>variant.available)?.colourHex||product.colour,selectedSize=size||product.variants.find((variant)=>variant.available)?.size||product.sizes[0]||''
  const variant=product.variants.find((entry)=>entry.available&&(!selectedSize||entry.size===selectedSize)&&(!selectedColour||entry.colourHex===selectedColour))??product.variants.find((entry)=>entry.available)
  const studioSearch = new URLSearchParams({ product: product.slug })
  if (variant) studioSearch.set('variant', variant.id)
  const add=()=>{if(variant)addToCart({productId:product.id,variantId:variant.id,quantity,colour:variant.colour??selectedColour,size:variant.size??selectedSize})}
  const safeDescription = sanitizeRichText(product.description)
  const summary = richTextSummary(product.description)
  const galleryImages = product.images?.length ? product.images : [product.image, product.alternateImage]
  const displayedImage = activeImage || product.image
  return <>
    <div className="pdp shell">
      <div className="pdp-gallery">
        <button className="pdp-main-image" onClick={() => setZoom(true)}>
          <img src={displayedImage} alt={product.name} />
          <span><ZoomIn /> Enlarge</span>
        </button>
        {galleryImages.length > 1 && <div className="pdp-thumbs">{galleryImages.map((image, index) => <button key={`${image}-${index}`} className={displayedImage === image ? 'is-selected' : ''} aria-label={`Show ${product.name} view ${index + 1}`} aria-pressed={displayedImage === image} onClick={() => setActiveImage(image)}><img src={image} alt="" /></button>)}</div>}
      </div>
      <div className="pdp-info">
        <nav aria-label="Breadcrumb">Home / {product.category}{product.subcategory ? ` / ${product.subcategory}` : ''}</nav>
        <h1>{product.name}</h1>
        <p className="pdp-sku">{variant?.sku??product.externalId} · {variant ? 'Ready to add' : 'Currently unavailable'}</p>
        <div className="pdp-price"><strong>{formatPrice(variant?.price??product.price)}</strong>{(variant?.originalPrice??product.originalPrice) && <del>{formatPrice(variant?.originalPrice??product.originalPrice!)}</del>}</div>
        {summary && <p className="pdp-summary">{summary}</p>}
        {product.colours.length > 0 && <fieldset><legend>Colour</legend><div className="colour-options">{product.colours.map((value) => <button key={value} style={{ background: value }} className={selectedColour === value ? 'is-selected' : ''} onClick={() => {setColour(value);setSize('')}} aria-label={`Select ${value}`} />)}</div></fieldset>}
        {product.sizes.length > 0 && <fieldset><legend>Size</legend><div className="size-options">{[...new Set(product.variants.filter((entry)=>!selectedColour||entry.colourHex===selectedColour).map((entry)=>entry.size).filter((value):value is string=>Boolean(value)))].map((value) => <button key={value} disabled={!product.variants.some((entry)=>entry.size===value&&entry.available)} className={selectedSize === value ? 'is-selected' : ''} onClick={() => setSize(value)}>{value}</button>)}</div></fieldset>}
        <div className="pdp-actions"><div className="quantity"><button onClick={() => setQuantity(Math.max(1, quantity - 1))} aria-label="Decrease quantity"><Minus /></button><span>{quantity}</span><button onClick={() => setQuantity(quantity + 1)} aria-label="Increase quantity"><Plus /></button></div><button className="button button--primary" disabled={!variant} onClick={add}><ShoppingBag /> {variant ? 'Add to bag' : 'Unavailable'}</button><button className={`icon-button pdp-wish ${wishlist.includes(product.id) ? 'is-saved' : ''}`} onClick={() => toggleWishlist(product.id)} aria-label="Toggle wishlist"><Heart fill={wishlist.includes(product.id) ? 'currentColor' : 'none'} /></button></div>
        <button className="button button--outline pdp-buy" disabled={!variant} onClick={add}>Buy now</button>
        {studioConfiguration.data?.enabled && studioConfiguration.data.productCategory && <Button className="pdp-customise" variant="outline" to={`${studioPath}/customise?${studioSearch}`}>Customise This Product</Button>}
        <div className="pdp-service"><div><Truck /><span><strong>Delivery estimate</strong>Calculated during checkout.</span></div><div><RotateCcw /><span><strong>Returns & exchanges</strong>Eligible purchases can be requested from your account.</span></div></div>
        <div className="pdp-accordions">
          <details open><summary>Product details</summary><p>Fabric: {product.fabric}{(variant?.colour??product.colour) && <><br />Colour: {variant?.colour??product.colour}</>}{product.occasion && <><br />Occasion: {product.occasion}</>}{product.collection && <><br />Collection: {product.collection}</>}</p></details>
          {safeDescription && <details><summary>Description</summary><div className="pdp-richtext" dangerouslySetInnerHTML={{__html:safeDescription}} /></details>}
          <details><summary>Care</summary><p>{product.care}</p></details>
        </div>
        <button className="share-link" onClick={() => navigator.clipboard?.writeText(location.href)}><Share2 /> Share this piece</button>
      </div>
    </div>
    {product.category === 'Sarees' && <section className="section shell"><h2 className="display-title">Complete this look</h2><CompleteLookBuilder baseId={product.id} /></section>}
    <ProductRow title="You may also love" products={related} />
    {zoom && <div className="image-zoom" role="dialog" aria-modal="true"><button onClick={() => setZoom(false)} aria-label="Close enlarged image">×</button><img src={displayedImage} alt={product.name} /></div>}
    <div className="sticky-mobile-cart"><span><strong>{product.name}</strong>{formatPrice(variant?.price??product.price)}</span><button onClick={add} disabled={!variant}>Add to bag</button></div>
  </>
}

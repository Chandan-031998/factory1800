import { useEffect, useMemo, useState } from 'react'
import { AnimatePresence, motion, useReducedMotion } from 'framer-motion'
import { Link } from 'react-router-dom'
import { ArrowLeft, ArrowRight, PackageCheck, Pause, Play, RefreshCw, ShieldCheck, Sparkles } from 'lucide-react'
import { ProductRow } from '../components/products/ProductRow'
import { SectionHeading } from '../components/common/SectionHeading'
import { Button } from '../components/common/Button'
import { CompleteLookBuilder } from '../components/products/CompleteLookBuilder'
import { usePageMeta } from '../hooks/usePageMeta'
import { useProducts } from '../hooks/useCatalog'
import { useQuery } from '@tanstack/react-query'
import { categoryService } from '../services/category'
import { storageService } from '../services/storage'
import { contentService } from '../services/content'
import { ResilientImage } from '../components/common/ResilientImage'
import { categoryFallback, storefrontCategorySlugs } from '../lib/categoryImages'

const heroSlides = [
  { image: '/images/hero.jpg', alt: 'Woman wearing a royal burgundy Banarasi saree', label: 'The signature collection', title: ['Tradition,', 'Reimagined.'], copy: 'Discover timeless sarees designed to celebrate every moment.', primary: 'Explore sarees', primaryTo: '/sarees', secondary: 'Discover the collection', secondaryTo: '/new-arrivals' },
  { image: '/images/hero-2.jpg', alt: 'Woman wearing an emerald Kanjivaram silk saree', label: 'The heritage silk edit', title: ['Emerald,', 'in full light.'], copy: 'Kanjivaram silk, composed in rich colour and enduring gold.', primary: 'Shop heritage silks', primaryTo: '/products?collection=Heritage%20Silks', secondary: 'Explore Kanjivaram', secondaryTo: '/products?query=Kanjivaram' },
  { image: '/images/hero-3.jpg', alt: 'Woman wearing an ivory organza saree with burgundy border', label: 'The modern classics', title: ['Quietly,', 'unforgettable.'], copy: 'Air-light organza and a line of burgundy for the modern occasion.', primary: 'Explore organza', primaryTo: '/fabric?fabric=Organza', secondary: 'Shop new arrivals', secondaryTo: '/new-arrivals' },
  { image: '/images/hero-4.jpg', alt: 'Woman wearing a rose embroidered festive saree', label: 'The celebration edit', title: ['Made for', 'the moment.'], copy: 'Rose, light and movement—an edit designed for celebration.', primary: 'Shop festive', primaryTo: '/occasion?occasion=Festive', secondary: 'View the occasion edit', secondaryTo: '/occasion' }
]

const HERO_INTERVAL = 5500

export default function Home() {
  const [slideIndex, setSlideIndex] = useState(0)
  const [paused, setPaused] = useState(false)
  const reduceMotion = useReducedMotion()
  const newArrivals = useProducts({ newOnly: true, pageSize: 8, sort: 'new' })
  const bestsellers = useProducts({ bestsellersOnly: true, pageSize: 8 })
  const categoryQuery = useQuery({ queryKey: ['categories'], queryFn: categoryService.list, staleTime: 300_000 })
  const occasionQuery = useQuery({ queryKey: ['occasions'], queryFn: categoryService.occasions, staleTime: 300_000 })
  const fabricQuery = useQuery({ queryKey: ['fabrics'], queryFn: categoryService.fabrics, staleTime: 300_000 })
  const bannerQuery = useQuery({ queryKey: ['banners'], queryFn: contentService.banners, staleTime: 300_000 })
  const slides = useMemo(() => bannerQuery.data?.length ? bannerQuery.data.map((banner) => ({ image: storageService.publicUrl('website-banners', banner.image_path), alt: banner.name, label: banner.placement, title: [banner.heading ?? banner.name, ''] as [string, string], copy: banner.body ?? '', primary: banner.link_label ?? 'Explore', primaryTo: banner.link_url ?? '/products', secondary: 'View the collection', secondaryTo: '/products' })) : import.meta.env.DEV ? heroSlides : [], [bannerQuery.data])
  const liveProducts = useMemo(() => [...(newArrivals.data?.items ?? []), ...(bestsellers.data?.items ?? [])].filter((item, index, all) => all.findIndex((candidate) => candidate.id === item.id) === index), [newArrivals.data, bestsellers.data])
  const storefrontCategories = useMemo(() => (categoryQuery.data ?? []).filter((category) => storefrontCategorySlugs.includes(category.slug)).sort((a, b) => a.sort_order - b.sort_order), [categoryQuery.data])
  const occasionCards = useMemo(() => (occasionQuery.data ?? []).slice(0, liveProducts.length).map((occasion, index) => ({ occasion, product: liveProducts[index] })), [occasionQuery.data, liveProducts])
  const collectionBands = useMemo(() => [
    { to: '/jewellery', label: 'Jewellery', title: 'Details that hold the gaze.', product: liveProducts[0] },
    { to: '/blouses', label: 'Blouses', title: 'The beginning of the silhouette.', product: liveProducts[1] },
    { to: '/saree-essentials', label: 'Essentials', title: 'Quiet support, beautiful drape.', product: liveProducts[2] },
  ].filter((item) => item.product), [liveProducts])
  usePageMeta('The Art of Draping', 'Discover premium sarees and coordinated ethnic accessories from factory1800.')
  useEffect(() => {
    slides.slice(1).forEach((item) => { const image = new Image(); image.src = item.image })
  }, [slides])
  useEffect(() => {
    if (paused || slides.length < 2) return
    const timer = window.setTimeout(() => setSlideIndex((current) => (current + 1) % slides.length), HERO_INTERVAL)
    return () => window.clearTimeout(timer)
  }, [paused, slideIndex, slides.length])
  const slide = slides.length ? slides[slideIndex % slides.length] : null
  const showSlide = (index: number) => setSlideIndex((index + slides.length) % slides.length)
  return <>
    {bannerQuery.isError && <CatalogNotice retry={() => void bannerQuery.refetch()} />}
    {slide ? <section className="hero" aria-roledescription="carousel" aria-label="Featured factory1800 collections">
      <AnimatePresence initial={false}>
        <motion.img key={slide.image} className="hero__image" src={slide.image} alt={slide.alt} initial={reduceMotion ? { opacity: 0 } : { opacity: 0, x: '6%', scale: 1.015 }} animate={{ opacity: 1, x: 0, scale: 1 }} exit={reduceMotion ? { opacity: 0 } : { opacity: 0, x: '-4%', scale: 1.01 }} transition={{ duration: reduceMotion ? .3 : .85, ease: [0.16, 1, 0.3, 1] }} />
      </AnimatePresence>
      <div className="hero__content">
        <div className="hero__copy" key={slide.image}>
          <span>{slide.label}</span><h1>{slide.title[0]}<br /><em>{slide.title[1]}</em></h1><p>{slide.copy}</p><div className="hero__actions"><Button to={slide.primaryTo}>{slide.primary}</Button><Button to={slide.secondaryTo} variant="outline">{slide.secondary}</Button></div>
        </div>
        <div className="hero__controls">
          <button className="hero__arrow" onClick={() => showSlide(slideIndex - 1)} aria-label="Previous hero slide"><ArrowLeft /></button>
          <div className="hero__dots">{slides.map((item, index) => <button key={item.image} className={index === slideIndex ? 'is-active' : ''} onClick={() => showSlide(index)} aria-label={`Show slide ${index + 1}: ${item.title.join(' ')}`} aria-current={index === slideIndex ? 'true' : undefined}>{index === slideIndex && <span key={slideIndex} style={{ animationDuration: `${HERO_INTERVAL}ms`, animationPlayState: paused ? 'paused' : 'running' }} />}</button>)}</div>
          <button className="hero__arrow" onClick={() => showSlide(slideIndex + 1)} aria-label="Next hero slide"><ArrowRight /></button>
          <button className="hero__pause" onClick={() => setPaused((value) => !value)} aria-label={paused ? 'Play hero slideshow' : 'Pause hero slideshow'}>{paused ? <Play /> : <Pause />}</button>
        </div>
      </div>
    </section> : <section className="section shell empty-state"><h1>factory1800</h1><p>Featured collections are being prepared.</p><Button to="/products">Explore all products</Button></section>}

    <section className="section shell category-section"><SectionHeading title="Begin with the piece" copy="A wardrobe built around the drape—and everything that completes it." />{categoryQuery.isError ? <CatalogNotice retry={()=>void categoryQuery.refetch()}/> : categoryQuery.isPending ? <div className="category-grid" aria-label="Loading category collections">{Array.from({ length: 5 }, (_, index) => <span className="category-skeleton" key={index}><i /><i /></span>)}</div> : storefrontCategories.length > 0 ? <div className="category-grid">{storefrontCategories.map((category, index) => <Link to={`/${category.slug}`} className={`category-tile category-tile--${index + 1}`} key={category.id}><ResilientImage src={category.image_path ? storageService.publicUrl('category-images', category.image_path) : null} fallbackSrc={categoryFallback(category.slug)} alt={`${category.name} collection`} loading="lazy" /><span>{category.name}<ArrowRight /></span></Link>)}</div> : <div className="empty-state"><p>Category collections are being prepared.</p></div>}</section>

    {newArrivals.isError ? <CatalogNotice retry={() => void newArrivals.refetch()} /> : <ProductRow title="Just arrived" copy="New textures, nuanced colour and silhouettes selected for the season." products={newArrivals.data?.items ?? []} />}

    {occasionQuery.isError ? <CatalogNotice retry={()=>void occasionQuery.refetch()}/> : occasionCards.length > 0 && <section className="section occasion-section"><div className="shell"><SectionHeading title="Dress the occasion" copy="Move from the everyday to the extraordinary without losing your sense of self." /><div className="occasion-grid">{occasionCards.map(({ occasion, product }, index) => <Link to={`/occasion?occasion=${encodeURIComponent(String(occasion.name))}`} key={occasion.id} className={index === 0 || index === 5 ? 'occasion-card occasion-card--large' : 'occasion-card'}><ResilientImage src={product.image} fallbackSrc={`/images/product-${(index % 8) + 1}.jpg`} alt={`${String(occasion.name)} edit featuring ${product.name}`} loading="lazy" /><span>{String(occasion.name)}</span></Link>)}</div></div></section>}

    <section className="editorial-split"><div className="editorial-split__image"><img src="/images/editorial.jpg" alt="Close view of an elegant saree drape" loading="lazy" /></div><div className="editorial-split__copy"><span>factory1800 Signature</span><h2>Woven with<br /><em>elegance</em></h2><p>Silk that holds the light. Borders that frame each step. A considered collection made for the beauty of arriving.</p><Button to="/products?collection=Heritage%20Silks">Discover the collection</Button></div></section>

    {fabricQuery.isError ? <CatalogNotice retry={()=>void fabricQuery.refetch()}/> : (fabricQuery.data?.length ?? 0) > 0 && <section className="section shell fabric-section"><SectionHeading title="The fabric of the story" /><div className="fabric-list">{fabricQuery.data!.map((fabric, index) => <Link to={`/fabric?fabric=${encodeURIComponent(String(fabric.name))}`} key={fabric.id}><span>{String(index + 1).padStart(2, '0')}</span>{String(fabric.name)}<ArrowRight /></Link>)}</div></section>}

    {bestsellers.isError ? <CatalogNotice retry={() => void bestsellers.refetch()} /> : <ProductRow title="The pieces everyone returns to" copy="Bestselling pieces chosen for colour, craft and ease." products={bestsellers.data?.items ?? []} />}

    {liveProducts.length > 0 && <section className="section complete-look-home shell"><SectionHeading title="One drape. The complete story." copy="Select the pieces that belong together, and make the look your own." /><CompleteLookBuilder compact /></section>}

    {collectionBands.length > 0 && <section className="collection-bands">{collectionBands.map(({ to, label, title, product }, index) => <Link to={to} key={to}><ResilientImage src={product?.image} fallbackSrc={`/images/product-${index + 5}.jpg`} alt={`${label} collection`} loading="lazy" /><span>{label}<h2>{title}</h2>Explore {label.toLowerCase()} <ArrowRight /></span></Link>)}</section>}

    <section className="section price-edit shell"><SectionHeading title="Find your edit" /><div>{[['Under ₹999',999],['Under ₹1,999',1999],['Under ₹2,999',2999],['Under ₹4,999',4999],['The Premium Edit',50000]].map(([label,price]) => <Link key={String(label)} to={`/products?maxPrice=${price}`}>{label}<ArrowRight /></Link>)}</div></section>

    <section className="brand-story"><div><span>The factory1800 perspective</span><h2>More than a saree.<br /><em>A statement.</em></h2><p>factory1800 begins with a simple idea: a saree is never only what you wear. It is how colour meets a moment, how a border traces your movement, and how the finishing details become entirely your own.</p><Button to="/about" variant="outline">Read our perspective</Button></div><img src="/images/story.jpg" alt="Saree styling detail" loading="lazy" /></section>

    {liveProducts.length>0&&<section className="section inspiration shell"><SectionHeading title="Ways to wear it" copy="An editorial gallery for colour, proportion and the finishing touch." /><div className="inspiration-grid">{liveProducts.slice(0,6).map((product, index) => <Link to={`/products/${product.slug}`} key={product.id}><ResilientImage src={product.image} fallbackSrc={`/images/product-${(index % 8) + 1}.jpg`} alt={product.name} loading="lazy" /></Link>)}</div></section>}

    <section className="benefits"><div className="shell">{[[PackageCheck,'Considered delivery','Delivery methods and charges are confirmed before you place an order.'],[RefreshCw,'Simple returns','Eligible delivered orders can be submitted for return or exchange from your account.'],[ShieldCheck,'Secure by design','Prices, discounts and stock are verified by the server.'],[Sparkles,'Complete the Look','Build a coordinated outfit in one thoughtful step.']].map(([Icon,title,copy]) => <div key={String(title)}><Icon /><h3>{String(title)}</h3><p>{String(copy)}</p></div>)}</div></section>

    <Newsletter />
  </>
}

function CatalogNotice({ retry }: { retry: () => void }) { return <section className="section shell empty-state"><h2>We couldn’t load these pieces.</h2><p>Check your connection and try again.</p><button className="button button--outline" onClick={retry}>Retry</button></section> }

function Newsletter() {
  const [status,setStatus]=useState(''),[busy,setBusy]=useState(false)
  const submit=async(event:React.FormEvent<HTMLFormElement>)=>{event.preventDefault();const form=event.currentTarget,input=form.elements.namedItem('email') as HTMLInputElement;if(!/^\S+@\S+\.\S+$/.test(input.value)){setStatus('Please enter a valid email address.');return}setBusy(true);try{const result=await contentService.subscribe(input.value,'homepage');setStatus(result.alreadyRegistered?'This email is already registered.':'Please check your inbox to confirm your subscription.');form.reset()}catch{setStatus('We could not save your subscription. Please try again.')}finally{setBusy(false)}}
  return <section className="newsletter"><div><h2>Be part of the<br /><em>factory1800 story</em></h2><p>Receive new edits, styling notes and considered inspiration.</p></div><form onSubmit={submit}><label htmlFor="home-email">Email address</label><div><input id="home-email" name="email" type="email" autoComplete="email" required placeholder="you@example.com" /><button disabled={busy}>{busy?'Saving…':'Subscribe'} {!busy&&<ArrowRight />}</button></div><small role="status">{status}</small></form></section>
}

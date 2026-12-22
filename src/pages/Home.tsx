import { homeBestsellers, homeNewArrivals } from '../features/seo/collection-query.mjs'
import { heroImageSizes, heroWebpSrcSet } from '../features/seo/storefront-images.mjs'
import { config } from '../features/seo/metadata.mjs'
import { useEffect, useMemo, useState } from 'react'
import { AnimatePresence, motion, useReducedMotion } from 'framer-motion'
import { Link } from 'react-router-dom'
import { ArrowLeft, ArrowRight, PackageCheck, Pause, Play, RefreshCw, ShieldCheck, Sparkles } from 'lucide-react'
import { ManagedHomeSections } from '../components/products/ManagedHomeSections'
import { storefrontLink } from '../lib/storefrontLink'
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
import { categoryFallback, categoryImage, storefrontCategorySlugs } from '../lib/categoryImages'

const HERO_INTERVAL = 5500
const heroPlacements = new Set([
  'hero',
  'the signature collection',
  'the heritage silk edit',
  'the modern classics',
  'the celebration edit',
])

function heroTitle(value: string) {
  const [first, ...rest] = value.split('\n')
  return [first, rest.join(' ')] as [string, string]
}

export default function Home() {
  const [slideIndex, setSlideIndex] = useState(0)
  const [paused, setPaused] = useState(false)
  const reduceMotion = useReducedMotion()
  const newArrivals = useProducts(homeNewArrivals)
  const bestsellers = useProducts(homeBestsellers)
  const categoryQuery = useQuery({ queryKey: ['categories'], queryFn: categoryService.list, staleTime: 300_000 })
  const occasionQuery = useQuery({ queryKey: ['occasions'], queryFn: categoryService.occasions, staleTime: 300_000 })
  const fabricQuery = useQuery({ queryKey: ['fabrics'], queryFn: categoryService.fabrics, staleTime: 300_000 })
  const bannerQuery = useQuery({ queryKey: ['banners'], queryFn: contentService.banners })
  const slides = useMemo(() => (bannerQuery.data ?? [])
    .filter(banner => heroPlacements.has(banner.placement.trim().toLowerCase()))
    .map(banner => ({
      id: banner.id,
      image: storageService.publicUrl('website-banners', banner.image_path),
      alt: banner.name,
      title: heroTitle(banner.heading ?? banner.name),
      copy: banner.body ?? '',
      primary: banner.link_label ?? 'Explore',
      primaryTo: storefrontLink(banner.link_url) ?? '/products',
    })), [bannerQuery.data])
  const liveProducts = useMemo(() => [...(newArrivals.data?.items ?? []), ...(bestsellers.data?.items ?? [])].filter((item, index, all) => all.findIndex((candidate) => candidate.id === item.id) === index), [newArrivals.data, bestsellers.data])
  const storefrontCategories = useMemo(() => (categoryQuery.data ?? []).filter((category) => storefrontCategorySlugs.includes(category.slug)).sort((a, b) => a.sort_order - b.sort_order), [categoryQuery.data])
  const occasionCards = useMemo(() => (occasionQuery.data ?? []).slice(0, liveProducts.length).map((occasion, index) => ({ occasion, product: liveProducts[index] })), [occasionQuery.data, liveProducts])
  const collectionBands = useMemo(() => [
    { to: '/jewellery', label: 'Jewellery', title: 'Details that hold the gaze.', product: liveProducts[0] },
    { to: '/blouses', label: 'Blouses', title: 'The beginning of the silhouette.', product: liveProducts[1] },
    { to: '/saree-essentials', label: 'Essentials', title: 'Quiet support, beautiful drape.', product: liveProducts[2] },
  ].filter((item) => item.product), [liveProducts])
  useEffect(() => {
    if (paused || slides.length < 2) return
    const timer = window.setTimeout(() => setSlideIndex((current) => (current + 1) % slides.length), HERO_INTERVAL)
    return () => window.clearTimeout(timer)
  }, [paused, slideIndex, slides.length])
  const slide = slides.length ? slides[slideIndex % slides.length] : null
  const heroSrcSet = slide && heroWebpSrcSet(slide.image)
  const showSlide = (index: number) => setSlideIndex((index + slides.length) % slides.length)
  usePageMeta(config.pages['/'][0], config.pages['/'][2], { ready:!bannerQuery.isPending })
  return <>
    {bannerQuery.isError && !bannerQuery.data ? <><section className="section shell"><h1>{config.pages['/'][0]}</h1></section><CatalogNotice subject="featured collections" retry={() => void bannerQuery.refetch()} /></> : bannerQuery.isPending ? <section className="section shell empty-state" role="status"><h1>{config.pages['/'][0]}</h1><p>Loading featured collections…</p></section> : slide ? <section className="hero" aria-roledescription="carousel" aria-label="Featured Factory1800 collections">
      <AnimatePresence initial={false}>
        <picture key={slide.id}>{heroSrcSet && <source type="image/webp" srcSet={heroSrcSet} sizes={heroImageSizes} />}<motion.img className="hero__image" src={slide.image} width={1672} height={941} alt={slide.alt} fetchPriority="high" initial={reduceMotion ? { opacity: 0 } : { opacity: 0, x: '6%', scale: 1.015 }} animate={{ opacity: 1, x: 0, scale: 1 }} exit={reduceMotion ? { opacity: 0 } : { opacity: 0, x: '-4%', scale: 1.01 }} transition={{ duration: reduceMotion ? .3 : .85, ease: [0.16, 1, 0.3, 1] }} /></picture>
      </AnimatePresence>
      <div className="hero__content">
        <div className="hero__copy" key={slide.id}>
          <span>{config.tagline}</span><h1>Sarees, Ethnic Wear &amp;<br /><em>Personalised Fashion</em></h1><p className="hero__campaign">{slide.title.filter(Boolean).join(" ")}</p><p>{slide.copy}</p><div className="hero__actions"><Button to={slide.primaryTo}>{slide.primary}</Button><Button to="/products" variant="outline">View the collection</Button></div>
        </div>
        <div className="hero__controls">
          <button className="hero__arrow" onClick={() => showSlide(slideIndex - 1)} aria-label="Previous hero slide"><ArrowLeft /></button>
          <div className="hero__dots">{slides.map((item, index) => <button key={item.id} className={index === slideIndex ? 'is-active' : ''} onClick={() => showSlide(index)} aria-label={`Show slide ${index + 1}: ${item.title.join(' ')}`} aria-current={index === slideIndex ? 'true' : undefined}>{index === slideIndex && <span key={slideIndex} style={{ animationDuration: `${HERO_INTERVAL}ms`, animationPlayState: paused ? 'paused' : 'running' }} />}</button>)}</div>
          <button className="hero__arrow" onClick={() => showSlide(slideIndex + 1)} aria-label="Next hero slide"><ArrowRight /></button>
          <button className="hero__pause" onClick={() => setPaused((value) => !value)} aria-label={paused ? 'Play hero slideshow' : 'Pause hero slideshow'}>{paused ? <Play /> : <Pause />}</button>
        </div>
      </div>
    </section> : <section className="section shell empty-state"><h1>{config.pages['/'][0]}</h1><p>Featured collections are being prepared.</p><Button to="/products">Explore all products</Button></section>}

    <ManagedHomeSections/>

    <section className="section shell category-section"><SectionHeading title="Begin with the piece" copy="A wardrobe built around the drape—and everything that completes it." />{categoryQuery.isError ? <CatalogNotice retry={()=>void categoryQuery.refetch()}/> : categoryQuery.isPending ? <div className="category-grid" role="status" aria-label="Loading category collections">{Array.from({ length: 5 }, (_, index) => <span className="category-skeleton" key={index}><i /><i /></span>)}</div> : storefrontCategories.length > 0 ? <div className="category-grid">{storefrontCategories.map((category, index) => <Link to={`/${category.slug}`} className={`category-tile category-tile--${index + 1}`} key={category.id}><ResilientImage src={categoryImage(category.slug, category.image_path)} fallbackSrc={categoryFallback(category.slug)} alt={`${category.name} collection`} loading="lazy" /><span>{category.name}<ArrowRight /></span></Link>)}</div> : <div className="empty-state"><p>Category collections are being prepared.</p></div>}</section>

    {newArrivals.isError && !newArrivals.data ? <CatalogNotice retry={() => void newArrivals.refetch()} /> : <ProductRow title="Just arrived" copy="New textures, nuanced colour and silhouettes selected for the season." products={newArrivals.data?.items ?? []} />}

    {occasionQuery.isError ? <CatalogNotice retry={()=>void occasionQuery.refetch()}/> : occasionCards.length > 0 && <section className="section occasion-section"><div className="shell"><SectionHeading title="Dress the occasion" copy="Move from the everyday to the extraordinary without losing your sense of self." /><div className="occasion-grid">{occasionCards.map(({ occasion, product }, index) => <Link to={`/occasion?occasion=${encodeURIComponent(String(occasion.name))}`} key={occasion.id} className={index === 0 && occasionCards.length >= 7 ? 'occasion-card occasion-card--large' : 'occasion-card'}><ResilientImage src={product.image} fallbackSrc={`/images/product-${(index % 8) + 1}.webp`} alt={`${String(occasion.name)} edit featuring ${product.name}`} loading="lazy" /><span className="occasion-card__label">{String(occasion.name)}</span></Link>)}</div></div></section>}

    <section className="editorial-split"><div className="editorial-split__image"><img src="/images/editorial.webp" alt="Close view of an elegant saree drape" loading="lazy" /></div><div className="editorial-split__copy"><span>Factory1800 Signature</span><h2>Woven with<br /><em>elegance</em></h2><p>Silk that holds the light. Borders that frame each step. A considered collection made for the beauty of arriving.</p><Button to="/products?collection=Heritage%20Silks">Discover the collection</Button></div></section>

    {fabricQuery.isError ? <CatalogNotice retry={()=>void fabricQuery.refetch()}/> : (fabricQuery.data?.length ?? 0) > 0 && <section className="section shell fabric-section"><SectionHeading title="The fabric of the story" /><div className="fabric-list">{fabricQuery.data!.map((fabric, index) => <Link to={`/fabric?fabric=${encodeURIComponent(String(fabric.name))}`} key={fabric.id}><span>{String(index + 1).padStart(2, '0')}</span>{String(fabric.name)}<ArrowRight /></Link>)}</div></section>}

    {bestsellers.isError && !bestsellers.data ? <CatalogNotice retry={() => void bestsellers.refetch()} /> : <ProductRow title="The pieces everyone returns to" copy="Bestselling pieces chosen for colour, craft and ease." products={bestsellers.data?.items ?? []} />}

    {liveProducts.length > 0 && <section className="section complete-look-home shell"><SectionHeading title="One drape. The complete story." copy="Select the pieces that belong together, and make the look your own." /><CompleteLookBuilder compact /></section>}

    {collectionBands.length > 0 && <section className="collection-bands">{collectionBands.map(({ to, label, title, product }, index) => <Link to={to} key={to}><ResilientImage src={product?.image} fallbackSrc={`/images/product-${index + 5}.webp`} alt={`${label} collection`} loading="lazy" /><span>{label}<h2>{title}</h2>Explore {label.toLowerCase()} <ArrowRight /></span></Link>)}</section>}

    <section className="section price-edit shell"><SectionHeading title="Find your edit" /><div>{[['Under ₹999',999],['Under ₹1,999',1999],['Under ₹2,999',2999],['Under ₹4,999',4999],['The Premium Edit',50000]].map(([label,price]) => <Link key={String(label)} to={`/products?maxPrice=${price}`}>{label}<ArrowRight /></Link>)}</div></section>

    <section className="brand-story">
      <div><span>The Factory1800 perspective</span><h2>More than a saree.<br /><em>A statement.</em></h2><p>Factory1800 begins with a simple idea: a saree is never only what you wear. It is how colour meets a moment, how a border traces your movement, and how the finishing details become entirely your own.</p><Button to="/about-us" variant="outline">Read our perspective</Button></div>
      <img
        src="/images/optimized/story-1197.webp"
        srcSet="/images/optimized/story-640.webp 640w, /images/optimized/story-1197.webp 1197w"
        sizes="(max-width: 760px) 100vw, 50vw"
        alt="Two women in cream-and-green and burgundy sarees"
        width={1197}
        height={1314}
        loading="lazy"
      />
    </section>

    {liveProducts.length>0&&<section className="section inspiration shell"><SectionHeading title="Ways to wear it" copy="An editorial gallery for colour, proportion and the finishing touch." /><div className="inspiration-grid">{liveProducts.slice(0,6).map((product, index) => <Link to={`/products/${product.slug}`} key={product.id}><ResilientImage src={product.image} fallbackSrc={`/images/product-${(index % 8) + 1}.webp`} alt={product.name} loading="lazy" /></Link>)}</div></section>}

    <section className="benefits"><div className="shell">{[[PackageCheck,'Considered delivery','Delivery methods and charges are confirmed before you place an order.'],[RefreshCw,'Simple returns','Eligible delivered orders can be submitted for return or exchange from your account.'],[ShieldCheck,'Secure by design','Prices, discounts and stock are verified by the server.'],[Sparkles,'Complete the Look','Build a coordinated outfit in one thoughtful step.']].map(([Icon,title,copy]) => <div key={String(title)}><Icon /><h3>{String(title)}</h3><p>{String(copy)}</p></div>)}</div></section>

    <Newsletter />
  </>
}

function CatalogNotice({ retry, subject = 'these pieces' }: { retry: () => void; subject?: string }) { return <section className="section shell empty-state" role="alert"><h2>We couldn’t load {subject}.</h2><p>The storefront service did not respond. Check your connection and try again.</p><button className="button button--outline" onClick={retry}>Retry</button></section> }

function Newsletter() {
  const [status,setStatus]=useState(''),[busy,setBusy]=useState(false)
  const submit=async(event:React.FormEvent<HTMLFormElement>)=>{event.preventDefault();const form=event.currentTarget,input=form.elements.namedItem('email') as HTMLInputElement;if(!/^\S+@\S+\.\S+$/.test(input.value)){setStatus('Please enter a valid email address.');return}setBusy(true);try{const result=await contentService.subscribe(input.value,'homepage');setStatus(result.alreadyRegistered?'This email is already registered.':'Subscription request received.');form.reset()}catch{setStatus('We could not save your subscription. Please try again.')}finally{setBusy(false)}}
  return <section className="newsletter"><div><h2>Be part of the<br /><em>Factory1800 story</em></h2><p>Receive new edits, styling notes and considered inspiration.</p></div><form onSubmit={submit}><label htmlFor="home-email">Email address</label><div><input id="home-email" name="email" type="email" autoComplete="email" required placeholder="you@example.com" /><button disabled={busy}>{busy?'Saving…':'Subscribe'} {!busy&&<ArrowRight />}</button></div><small role="status">{status}</small></form></section>
}

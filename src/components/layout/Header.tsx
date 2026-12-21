import { lazy, Suspense, useState } from 'react'
import { Link, NavLink } from 'react-router-dom'
import { Menu, Search, UserRound, Heart, ShoppingBag, X, ChevronDown } from 'lucide-react'
import { useShopStore } from '../../store/useShopStore'
import { BrandLogo } from '../BrandLogo'
import { useQuery } from '@tanstack/react-query'
import { config } from '../../features/seo/metadata.mjs'
import { storefrontLink } from '../../lib/storefrontLink'
import { contentService } from '../../services/content'

const SearchOverlay = lazy(() => import('../products/SearchOverlay').then(module => ({ default: module.SearchOverlay })))

export function Header() {
  const [menuOpen, setMenuOpen] = useState(false)
  const [searchOpen, setSearchOpen] = useState(false)
  const cart = useShopStore((s) => s.cart)
  const wishlist = useShopStore((s) => s.wishlist)
  const setCartOpen = useShopStore((s) => s.setCartOpen)
  const count = cart.reduce((total, item) => total + item.quantity, 0)
  const navigation=useQuery({queryKey:['navigation'],queryFn:contentService.navigation})
  const published = (navigation.data??[]).filter(item=>item.menu_key==='primary'&&!item.parent_id&&
    item.url.startsWith('/')&&storefrontLink(item.url)).map(item=>[item.label,item.url])
  const links = published.length ? published : Object.entries(config.navigation).slice(0,6).map(([path,label])=>[label,path])
  const showStudioLink = !links.some(([, path]) => path.replace(/\/$/, '') === '/custom-studio')

  return <>
    <div className="announcement">An edit for every occasion <span>•</span> Prices and availability verified at checkout</div>
    <header className="site-header">
      <div className="header-main shell">
        <button className="icon-button mobile-only" onClick={() => setMenuOpen(true)} aria-label="Open menu" aria-expanded={menuOpen}><Menu /></button>
        <div className="header-actions header-actions--left desktop-only"><button className="search-trigger" onClick={() => setSearchOpen(true)}><Search size={19} /> Search the collection</button></div>
        <Link to="/" className="wordmark" aria-label="Factory1800 home"><BrandLogo alt="" /></Link>
        <div className="header-actions desktop-only">
          <button className="icon-button" onClick={() => setSearchOpen(true)} aria-label="Search"><Search /></button>
          <Link className="icon-button" to="/account" aria-label="Account"><UserRound /></Link>
          <Link className="icon-button count-wrap" to="/wishlist" aria-label={`Wishlist with ${wishlist.length} items`}><Heart /><em>{wishlist.length}</em></Link>
          <button className="icon-button count-wrap" onClick={() => setCartOpen(true)} aria-label={`Bag with ${count} items`}><ShoppingBag /><em>{count}</em></button>
        </div>
        <div className="mobile-header-actions mobile-only">
          <button className="icon-button" onClick={() => setSearchOpen(true)} aria-label="Search"><Search /></button>
          <button className="icon-button count-wrap" onClick={() => setCartOpen(true)} aria-label={`Bag with ${count} items`}><ShoppingBag /><em>{count}</em></button>
        </div>
      </div>
      <nav className="desktop-nav desktop-only" aria-label="Primary navigation">
        {links.map(([label, path]) => <NavLink key={path} to={path}>{label}{['Sarees','Blouses','Jewellery','Accessories','Shop by Occasion'].includes(label) && <ChevronDown size={13} />}</NavLink>)}
        {showStudioLink && <NavLink to="/custom-studio">Custom Studio</NavLink>}
      </nav>
    </header>
    <aside className={`mobile-menu ${menuOpen ? 'is-open' : ''}`} aria-hidden={!menuOpen} inert={!menuOpen} role="dialog" aria-modal="true" aria-label="Navigation menu">
      <button className="icon-button mobile-menu__close" onClick={() => setMenuOpen(false)} aria-label="Close menu"><X /></button>
      <Link to="/" className="wordmark" aria-label="Factory1800 home" onClick={() => setMenuOpen(false)}><BrandLogo alt="" /></Link>
      <nav>{links.map(([label, path]) => <NavLink key={path} to={path} onClick={() => setMenuOpen(false)}>{label}</NavLink>)}{showStudioLink && <NavLink to="/custom-studio" onClick={() => setMenuOpen(false)}>Custom Studio</NavLink>}</nav>
      <div className="mobile-menu__utility"><Link to="/login">Sign in</Link><Link to="/wishlist">Saved pieces</Link></div>
    </aside>
    {menuOpen && <button className="scrim" aria-label="Close menu" onClick={() => setMenuOpen(false)} />}
    {searchOpen && <Suspense fallback={null}><SearchOverlay open={searchOpen} onClose={() => setSearchOpen(false)} /></Suspense>}
  </>
}

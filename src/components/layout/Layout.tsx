import { Fragment, Suspense } from 'react'
import { Outlet, useLocation } from 'react-router-dom'
import { Header } from './Header'
import { Footer } from './Footer'
import { MobileBottomNav } from './MobileBottomNav'
import { CartDrawer } from './CartDrawer'

export function Layout() {
  const { pathname } = useLocation()
  return <>
    <a className="skip-link" href="#main">Skip to content</a>
    <Header />
    <main id="main">
      <Suspense fallback={<div className="storefront-route-placeholder" aria-busy="true" />}>
        <Fragment key={pathname}><Outlet /></Fragment>
      </Suspense>
    </main>
    <Footer />
    <MobileBottomNav />
    <CartDrawer />
  </>
}

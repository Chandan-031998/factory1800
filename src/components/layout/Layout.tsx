import { Outlet } from 'react-router-dom'
import { Header } from './Header'
import { Footer } from './Footer'
import { MobileBottomNav } from './MobileBottomNav'
import { CartDrawer } from './CartDrawer'

export function Layout() { return <><a className="skip-link" href="#main">Skip to content</a><Header /><main id="main"><Outlet /></main><Footer /><MobileBottomNav /><CartDrawer /></> }

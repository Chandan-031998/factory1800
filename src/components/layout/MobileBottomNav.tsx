import { Home, Grid2X2, Search, Heart, UserRound } from 'lucide-react'
import { NavLink } from 'react-router-dom'

const items = [[Home,'Home','/'],[Grid2X2,'Categories','/products'],[Search,'Search','/search'],[Heart,'Wishlist','/wishlist'],[UserRound,'Account','/account']] as const
export function MobileBottomNav() { return <nav className="mobile-bottom-nav" aria-label="Mobile navigation">{items.map(([Icon,label,path]) => <NavLink key={path} to={path}><Icon /><span>{label}</span></NavLink>)}</nav> }

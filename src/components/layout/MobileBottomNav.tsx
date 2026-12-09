import { Home, Grid2X2, Search, Heart, UserRound, Scissors } from 'lucide-react'
import { NavLink } from 'react-router-dom'

const items = [[Home,'Home','/'],[Grid2X2,'Categories','/products'],[Search,'Search','/search'],[Heart,'Wishlist','/wishlist'],[Scissors,'Custom Studio','/custom-studio'],[UserRound,'Account','/account']] as const
export function MobileBottomNav() { return <nav className="mobile-bottom-nav" aria-label="Mobile navigation">{items.map(([Icon,label,path]) => <NavLink key={path} to={path}><Icon /><span>{label}</span></NavLink>)}</nav> }

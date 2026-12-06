/* eslint-disable react-hooks/set-state-in-effect */
import {useEffect,useRef,useState} from 'react'
import {NavLink,Outlet,useLocation,useNavigate} from 'react-router-dom'
import {useQuery,useQueryClient} from '@tanstack/react-query'
import {LayoutDashboard,Package,Boxes,ShoppingBag,Users,Tags,Layers3,PanelTop,MessagesSquare,FileBarChart,Settings,ScrollText,Search,Bell,Menu,X,LogOut,ChevronRight,PanelLeftClose,PanelLeftOpen,ExternalLink,FolderTree,Undo2,Star,Mail,UserRound,Image,TicketPercent,ChevronDown} from 'lucide-react'
import {BrandLogo} from '../BrandLogo'
import {AdminProvider} from '../../context/AdminContext'
import {useAuth} from '../../context/AuthContext'
import {authService} from '../../services/auth'
import {adminDataService} from '../../services/adminData'
import '../../styles/admin.css'

const groups=[
  {label:'Overview',items:[['Dashboard','/admin/dashboard',LayoutDashboard]]},
  {label:'Catalogue',items:[['Products','/admin/products',Package],['Categories','/admin/categories',FolderTree],['Subcategories','/admin/subcategories',Layers3],['Collections','/admin/collections',ShoppingBag],['Inventory','/admin/inventory',Boxes],['Complete the Look','/admin/complete-look',Tags]]},
  {label:'Sales',items:[['Orders','/admin/orders',ShoppingBag],['Customers','/admin/customers',Users],['Returns & Refunds','/admin/returns',Undo2]]},
  {label:'Marketing',items:[['Coupons & Offers','/admin/coupons',TicketPercent],['Banners & Homepage','/admin/banners',Image],['Website Content','/admin/content',PanelTop],['Reviews','/admin/reviews',Star],['Newsletter Subscribers','/admin/newsletters',Mail],['Customer Enquiries','/admin/enquiries',MessagesSquare]]},
  {label:'Management',items:[['Reports & Analytics','/admin/reports',FileBarChart],['Settings','/admin/settings',Settings],['Audit Logs','/admin/audit-logs',ScrollText],['My Profile','/admin/profile',UserRound]]},
] as const

export function AdminLayout(){return <AdminProvider><AdminShell/></AdminProvider>}

function AdminShell(){
  const [collapsed,setCollapsed]=useState(false),[mobile,setMobile]=useState(false),[search,setSearch]=useState(''),[searchOpen,setSearchOpen]=useState(false),[notices,setNotices]=useState(false),[profileOpen,setProfileOpen]=useState(false),[loggingOut,setLoggingOut]=useState(false)
  const {user}=useAuth(),location=useLocation(),navigate=useNavigate(),client=useQueryClient(),searchRef=useRef<HTMLDivElement>(null)
  const results=useQuery({queryKey:['admin','search',search],queryFn:()=>adminDataService.search(search),enabled:searchOpen&&search.trim().length>1})
  const notifications=useQuery({queryKey:['admin','notifications'],queryFn:adminDataService.notifications,enabled:notices})
  useEffect(()=>{setMobile(false);setProfileOpen(false);setNotices(false)},[location.pathname])
  useEffect(()=>{const close=(event:MouseEvent)=>{if(searchRef.current&&!searchRef.current.contains(event.target as Node))setSearchOpen(false)};document.addEventListener('mousedown',close);return()=>document.removeEventListener('mousedown',close)},[])
  const logout=async()=>{setLoggingOut(true);await authService.signOut();client.removeQueries({queryKey:['admin']});client.removeQueries({queryKey:['admin-access']});navigate('/admin/login',{replace:true})}
  const segments=location.pathname.split('/').filter(Boolean).slice(1)
  const name=String(user?.user_metadata?.full_name||'Admin')
  return <div className={`admin-shell ${collapsed?'is-collapsed':''}`}>
    <aside className={`admin-sidebar ${mobile?'is-open':''}`}><header><BrandLogo alt="FACTORY1800"/><button onClick={()=>setCollapsed(value=>!value)} aria-label={collapsed?'Expand sidebar':'Collapse sidebar'}>{collapsed?<PanelLeftOpen/>:<PanelLeftClose/>}</button><button className="admin-mobile-close" onClick={()=>setMobile(false)} aria-label="Close navigation"><X/></button></header>
      <nav aria-label="Admin navigation">{groups.map(group=><section key={group.label}><h2>{group.label}</h2>{group.items.map(([label,path,Icon])=><NavLink end={path==='/admin/dashboard'} to={path} key={path}><Icon/><span>{label}</span></NavLink>)}</section>)}</nav>
      <footer><a className="admin-sidebar-website" href="/" target="_blank" rel="noreferrer"><ExternalLink/><span>View Website</span></a><button className="admin-sidebar-logout" onClick={()=>void logout()} disabled={loggingOut}><LogOut/><span>{loggingOut?'Signing out…':'Logout'}</span></button></footer>
    </aside>
    {mobile&&<button className="admin-nav-scrim" onClick={()=>setMobile(false)} aria-label="Close navigation"/>}
    <main className="admin-main"><header className="admin-topbar"><button className="admin-menu" onClick={()=>setMobile(true)} aria-label="Open navigation"><Menu/></button>
      <div className="admin-search" ref={searchRef}><Search/><input value={search} onFocus={()=>setSearchOpen(true)} onChange={event=>setSearch(event.target.value)} placeholder="Search products, orders, customers…" aria-label="Global admin search"/><kbd>⌘ K</kbd>{searchOpen&&search.length>1&&<div className="admin-search-results">{results.isLoading?<p>Searching live records…</p>:results.data?.length?results.data.map(item=><button key={`${item.type}-${item.id}`} onClick={()=>{navigate(item.url);setSearchOpen(false);setSearch('')}}><span>{item.label}</span><small>{item.type}</small></button>):<p>No matching records.</p>}</div>}</div>
      <div className="admin-top-actions"><a className="admin-view-site" href="/" target="_blank" rel="noreferrer">View Website<ExternalLink/></a><button onClick={()=>{setNotices(value=>!value);setProfileOpen(false)}} aria-label="Notifications"><Bell/></button><button className="admin-profile-trigger" onClick={()=>{setProfileOpen(value=>!value);setNotices(false)}} aria-expanded={profileOpen}><span className="admin-avatar">{name[0].toUpperCase()}</span><span><strong>{name}</strong><small>{user?.email}</small></span><ChevronDown/></button>
        {notices&&<div className="admin-notifications"><h3>Notifications</h3>{notifications.isLoading?<p>Loading…</p>:notifications.data?.length?notifications.data.map(item=><article key={item.id}><strong>{String(item.title??'Notification')}</strong><p>{String(item.body??'')}</p></article>):<p>No new notifications.</p>}</div>}
        {profileOpen&&<div className="admin-profile-menu"><header><strong>{name}</strong><span>{user?.email}</span><small>Admin</small></header><NavLink to="/admin/profile"><UserRound/>My Profile</NavLink><NavLink to="/admin/profile#security"><Settings/>Security & password</NavLink><button onClick={()=>void logout()}><LogOut/>Logout</button></div>}
      </div></header>
      <div className="admin-breadcrumbs"><NavLink to="/admin/dashboard">Admin</NavLink>{segments.map(segment=><span key={segment}><ChevronRight/><span>{segment.replaceAll('-',' ')}</span></span>)}</div><div className="admin-content"><Outlet/></div>
    </main>
  </div>
}

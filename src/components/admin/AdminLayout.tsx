/* eslint-disable react-hooks/set-state-in-effect */
import {Fragment,Suspense,useEffect,useLayoutEffect,useRef,useState} from 'react'
import {NavLink,Outlet,useLocation,useNavigate} from 'react-router-dom'
import {useQuery,useQueryClient} from '@tanstack/react-query'
import {LayoutDashboard,Package,Boxes,ShoppingBag,Users,Tags,Layers3,PanelTop,MessagesSquare,FileBarChart,Settings,ScrollText,Search,Bell,Menu,X,LogOut,ChevronRight,PanelLeftClose,PanelLeftOpen,ExternalLink,FolderTree,Undo2,Star,Mail,UserRound,Image,TicketPercent,ChevronDown,Truck} from 'lucide-react'
import {BrandLogo} from '../BrandLogo'
import {VendorNavigation} from './VendorNavigation'
import {isStudioId} from '../../features/custom-studio/draft'
import {StudioNavigation} from '../../features/studio-management/Navigation'
import {AdminProvider,useAdmin} from '../../context/AdminContext'
import {adminLanding,canOpenAdminPath} from '../../lib/adminAccess'
import {useAuth} from '../../context/AuthContext'
import {authService} from '../../services/auth'
import {adminDataService} from '../../services/adminData'
import {notificationService} from '../../services/notifications'
import '../../styles/admin.css'

const groups=[
  {label:'Overview',items:[['Dashboard','/admin/dashboard',LayoutDashboard]]},
  {label:'Catalogue',items:[['Products','/admin/products',Package],['Categories','/admin/categories',FolderTree],['Subcategories','/admin/subcategories',Layers3],['Collections','/admin/collections',ShoppingBag],['Inventory','/admin/inventory',Boxes],['Shipping Management','/admin/shipping',Truck],['Vendor Product Assignment','/admin/vendors/assignments',Users],['Complete the Look','/admin/complete-look',Tags]]},
  {label:'Sales',items:[['Customer Orders','/admin/orders',ShoppingBag],['Vendor Order Allocation','/admin/vendors/orders',Package],
    ['Custom Product Requests','/admin/custom-studio/requests',MessagesSquare],['Customer Quotations','/admin/custom-studio/quotations',ScrollText],['Customer Payments','/admin/payments',ScrollText],['Customers','/admin/customers',Users]]},
  {label:'Logistics',items:[['Pickups & Shipments','/admin/vendors/shipping',Boxes],['Returns & Refunds','/admin/returns',Undo2]]},
  {label:'Finance',items:[['Vendor Settlements','/admin/vendors/settlements',ScrollText],['Vendor Invoices','/admin/vendors/vendor-invoices',ScrollText],['Transaction History','/admin/vendors/transactions',ScrollText],['Profit & Margin Reports','/admin/reports',FileBarChart],['Custom Studio Finance','/admin/custom-studio/finances',FileBarChart]]},
  {label:'Marketing',items:[['Coupons & Offers','/admin/coupons',TicketPercent],['Banners & Homepage','/admin/banners',Image],['Website Content','/admin/content',PanelTop],['Reviews','/admin/reviews',Star],['Newsletter Subscribers','/admin/newsletters',Mail],['Customer Enquiries','/admin/enquiries',MessagesSquare]]},
  {label:'Management',items:[['Settings','/admin/settings',Settings],['Grievance Complaints','/admin/grievances',ScrollText],['Audit Logs','/admin/audit-logs',ScrollText],['My Profile','/admin/profile',UserRound]]},
] as const

export function AdminLayout(){return <AdminProvider><AdminShell/></AdminProvider>}

const mobileSidebarQuery = '(max-width: 850px)'

function AdminShell(){
  const [collapsed,setCollapsed]=useState(false),[mobile,setMobile]=useState(false),[search,setSearch]=useState(''),[searchOpen,setSearchOpen]=useState(false),[notices,setNotices]=useState(false),[profileOpen,setProfileOpen]=useState(false),[loggingOut,setLoggingOut]=useState(false)
  const [mobileViewport,setMobileViewport]=useState(()=>window.matchMedia(mobileSidebarQuery).matches)
  const {user}=useAuth(),location=useLocation(),navigate=useNavigate(),client=useQueryClient(),searchRef=useRef<HTMLDivElement>(null)
  const access=useAdmin()
  const mainRef=useRef<HTMLElement>(null)
  const results=useQuery({queryKey:['admin','search',search],queryFn:()=>adminDataService.search(search),enabled:searchOpen&&search.trim().length>1})
  const notifications=useQuery({queryKey:['admin','notifications',user?.id],queryFn:()=>adminDataService.notifications(user!.id),enabled:notices&&Boolean(user)})
  const unread=useQuery({queryKey:['admin','notifications',user?.id,'unread'],queryFn:()=>adminDataService.unreadNotifications(user!.id),enabled:Boolean(user),refetchInterval:60_000,retry:false})
  const [noticeError,setNoticeError]=useState(''),[readingAll,setReadingAll]=useState(false)
  const readNotice=async(id:string,destination?:string)=>{
    try{
      setNoticeError('')
      await notificationService.markRead(id)
      void client.invalidateQueries({queryKey:['admin','notifications',user?.id]})
      if(destination)navigate(destination)
    }catch{
      setNoticeError('Could not mark the notification as read.')
    }
  }
  const markAllNotices=async()=>{
    setNoticeError('')
    setReadingAll(true)
    try{
      await notificationService.markAll()
      await client.invalidateQueries({queryKey:['admin','notifications',user?.id]})
    }catch{
      setNoticeError('Could not mark all notifications as read.')
    }finally{
      setReadingAll(false)
    }
  }
  useEffect(()=>{
    const media=window.matchMedia(mobileSidebarQuery)
    const update=()=>setMobileViewport(media.matches)
    media.addEventListener('change',update)
    update()
    return()=>media.removeEventListener('change',update)
  },[])
  useLayoutEffect(()=>{mainRef.current?.scrollTo({top:0,left:0,behavior:'instant'})},[location.pathname])
  useEffect(()=>{setMobile(false);setProfileOpen(false);setNotices(false);setSearchOpen(false);setSearch('')},[location.pathname])
  useEffect(()=>{const close=(event:MouseEvent)=>{if(searchRef.current&&!searchRef.current.contains(event.target as Node))setSearchOpen(false)};document.addEventListener('mousedown',close);return()=>document.removeEventListener('mousedown',close)},[])
  const logout=async()=>{setLoggingOut(true);await authService.signOut();client.removeQueries({queryKey:['admin']});client.removeQueries({queryKey:['admin-access']});navigate('/admin/login',{replace:true})}
  const sidebarCollapsed=collapsed&&!mobileViewport
  const segments=location.pathname.split('/').filter(Boolean).slice(1)
  const name=String(user?.user_metadata?.full_name||'Admin')
  return <div className={`admin-shell ${sidebarCollapsed?'is-collapsed':''}`}>
    <aside className={`admin-sidebar ${mobile?'is-open':''}`}><header><BrandLogo alt="FACTORY1800"/><button onClick={()=>setCollapsed(value=>!value)} aria-label={collapsed?'Expand sidebar':'Collapse sidebar'}>{collapsed?<PanelLeftOpen/>:<PanelLeftClose/>}</button><button className="admin-mobile-close" onClick={()=>setMobile(false)} aria-label="Close navigation"><X/></button></header>
      <nav aria-label="Admin navigation">
        {groups.map(group=>{const links=group.items.filter(([,path])=>canOpenAdminPath(access,path));return <Fragment key={group.label}>{links.length>0&&<section><h2>{group.label}</h2>{links.map(([label,path,Icon])=><NavLink end={path==='/admin/dashboard'} to={path} key={path} aria-label={label}><Icon/><span>{label}</span></NavLink>)}</section>}{group.label==='Sales'&&access.isAdmin&&<><VendorNavigation sidebarCollapsed={sidebarCollapsed} expandSidebar={()=>setCollapsed(false)}/><StudioNavigation collapsed={sidebarCollapsed} expand={()=>setCollapsed(false)}/></>}</Fragment>})}
      </nav>
      <footer><a className="admin-sidebar-website" aria-label="View Website" href="/" target="_blank" rel="noreferrer"><ExternalLink/><span>View Website</span></a><button className="admin-sidebar-logout" aria-label={loggingOut?'Signing out…':'Logout'} onClick={()=>void logout()} disabled={loggingOut}><LogOut/><span>{loggingOut?'Signing out…':'Logout'}</span></button></footer>
    </aside>
    {mobile&&<button className="admin-nav-scrim" onClick={()=>setMobile(false)} aria-label="Close navigation"/>}
    <main className="admin-main" ref={mainRef}><header className="admin-topbar"><button className="admin-menu" onClick={()=>setMobile(true)} aria-label="Open navigation"><Menu/></button>
      <div className="admin-search" ref={searchRef}><Search/><input value={search} onFocus={()=>setSearchOpen(true)} onChange={event=>setSearch(event.target.value)} placeholder="Search products, orders, customers…" aria-label="Global admin search"/><kbd>⌘ K</kbd>{searchOpen&&search.length>1&&<div className="admin-search-results">{results.isLoading?<p>Searching live records…</p>:results.data?.length?results.data.filter(item=>canOpenAdminPath(access,item.url)).map(item=><button key={`${item.type}-${item.id}`} onClick={()=>{navigate(item.url);setSearchOpen(false);setSearch('')}}><span>{item.label}</span><small>{item.type}</small></button>):<p>No matching records.</p>}</div>}</div>
      <div className="admin-top-actions"><a className="admin-view-site" href="/" target="_blank" rel="noreferrer">View Website<ExternalLink/></a><button onClick={()=>{setNotices(value=>!value);setProfileOpen(false);setNoticeError('')}} className="admin-notification-trigger" aria-expanded={notices} aria-label={unread.data?`Notifications, ${unread.data} unread`:'Notifications'}><Bell/>{Boolean(unread.data)&&<b aria-hidden="true">{unread.data}</b>}</button><button className="admin-profile-trigger" onClick={()=>{setProfileOpen(value=>!value);setNotices(false)}} aria-expanded={profileOpen}><span className="admin-avatar">{name[0].toUpperCase()}</span><span><strong>{name}</strong><small>{user?.email}</small></span><ChevronDown/></button>
        {notices&&<div className="admin-notifications"><h3>Notifications</h3><div className="admin-vendor-actions">
          <button type="button" onClick={()=>void client.invalidateQueries({queryKey:['admin','notifications',user?.id]})}>Refresh</button>
          {Boolean(unread.data)&&<button type="button" disabled={readingAll} onClick={()=>void markAllNotices()}>Mark all as read</button>}
        </div>{noticeError&&<p role="alert">{noticeError}</p>}{notifications.isLoading?<p>Loading…</p>:notifications.isError?<p role="alert">Notifications could not be loaded.</p>:notifications.data?.length?notifications.data.map(item=>{
          const data=item.data&&typeof item.data==='object'&&!Array.isArray(item.data)?item.data:null
          const studioId=data?.customisation_request_id
          const isStudioAdminNotice=String(item.type).startsWith('studio.')&&data?.audience==='admin'&&typeof studioId==='string'&&isStudioId(studioId)
          const legacyQuote = item.type === 'vendor_activity' && data?.url === '/admin/vendors/quotations'
          const destination=legacyQuote ? '/admin/vendors/quotations/legacy' : isStudioAdminNotice ? `/admin/custom-studio/requests/${studioId}${/^studio\.(support_received|supplier_(stage|shortage|issue|extra_charge|extension|shipment))$/.test(String(item.type))?'?tab=production':''}`
            : typeof data?.url==='string'&&(/^\/admin\/(?:vendors\/|products\/|returns\?|orders\/)/.test(data.url))?data.url:undefined
          return <article key={item.id}><strong>{String(item.title??'Notification')}</strong><p>{String(item.body??'')}</p>{(!item.read_at||destination)&&<button type="button" onClick={()=>void readNotice(item.id,destination)}>{destination?'Open record':'Mark as read'}</button>}</article>
        }):<p>No new notifications.</p>}</div>}
        {profileOpen&&<div className="admin-profile-menu"><header><strong>{name}</strong><span>{user?.email}</span><small>Admin</small></header><NavLink to="/admin/profile"><UserRound/>My Profile</NavLink><NavLink to="/admin/profile#security"><Settings/>Security & password</NavLink><button onClick={()=>void logout()}><LogOut/>Logout</button></div>}
      </div></header>
      <div className="admin-breadcrumbs"><NavLink to={adminLanding(access)}>Admin</NavLink>{segments.map(segment=><span key={segment}><ChevronRight/><span>{segment.replaceAll('-',' ')}</span></span>)}</div>
      <div className="admin-content">
        {/* Reset page-local state on pathname changes while the navigation stays mounted. */}
        <Suspense key={location.pathname} fallback={<div className="page-loader" role="status"><span/><span/><span/><p>Preparing the workspace…</p></div>}>
          <Outlet/>
        </Suspense>
      </div>
    </main>
  </div>
}

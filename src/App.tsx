import { lazy, Suspense } from 'react'
import { Navigate, Route, Routes, useLocation } from 'react-router-dom'
import { AnimatePresence, motion } from 'framer-motion'
import { Layout } from './components/layout/Layout'
import { ProtectedRoute } from './components/auth/ProtectedRoute'
import { AdminRoute } from './components/auth/AdminRoute'
import { AdminLayout } from './components/admin/AdminLayout'

const Home=lazy(()=>import('./pages/Home')),Catalog=lazy(()=>import('./pages/Catalog')),ProductDetails=lazy(()=>import('./pages/ProductDetails')),Cart=lazy(()=>import('./pages/Cart')),Wishlist=lazy(()=>import('./pages/Wishlist')),CompleteLook=lazy(()=>import('./pages/CompleteLook')),Search=lazy(()=>import('./pages/Search')),Checkout=lazy(()=>import('./pages/Checkout')),Auth=lazy(()=>import('./pages/Auth')),Account=lazy(()=>import('./pages/Account')),InfoPage=lazy(()=>import('./pages/InfoPage')),TrackOrder=lazy(()=>import('./pages/TrackOrder')),NotFound=lazy(()=>import('./pages/NotFound')),AuthCallback=lazy(()=>import('./pages/AuthCallback')),AdminLogin=lazy(()=>import('./pages/AdminLogin'))
const AdminOverview=lazy(()=>import('./pages/admin/AdminOverview')),AdminProducts=lazy(()=>import('./pages/admin/AdminProducts')),AdminProductEditor=lazy(()=>import('./pages/admin/AdminProductEditor')),AdminCatalog=lazy(()=>import('./pages/admin/AdminCatalog')),AdminInventory=lazy(()=>import('./pages/admin/AdminInventory')),AdminOrders=lazy(()=>import('./pages/admin/AdminOrders')),AdminCustomers=lazy(()=>import('./pages/admin/AdminCustomers')),AdminWorkspace=lazy(()=>import('./pages/admin/AdminWorkspace')),AdminReports=lazy(()=>import('./pages/admin/AdminReports')),AdminSettings=lazy(()=>import('./pages/admin/AdminSettings')),AdminProfile=lazy(()=>import('./pages/admin/AdminProfile'))

const StudioLanding = lazy(() => import('./features/custom-studio/StudioLanding'))
const StudioWizard = lazy(() => import('./features/custom-studio/StudioWizard'))
const StudioConfirmation = lazy(() => import('./features/custom-studio/StudioConfirmation'))

function PageLoader(){return <div className="page-loader" role="status"><span/><span/><span/><p>Preparing the workspace…</p></div>}

export default function App(){const location=useLocation();return <Suspense fallback={<PageLoader/>}><AnimatePresence mode="wait"><motion.div key={location.pathname} initial={{opacity:.7}} animate={{opacity:1}} exit={{opacity:0}} transition={{duration:.16}}><Routes location={location}>
  <Route element={<Layout/>}><Route index element={<Home/>}/>{['products','sarees','blouses','jewellery','accessories','saree-essentials','new-arrivals','bestsellers','occasion','fabric'].map(path=><Route key={path} path={path} element={<Catalog/>}/>)}<Route path="products/:slug" element={<ProductDetails/>}/><Route path="complete-the-look" element={<CompleteLook/>}/>
  <Route path="custom-studio">
    <Route index element={<StudioLanding/>}/>
    <Route path="customise" element={<StudioWizard mode="existing"/>}/>
    <Route path="create-design" element={<StudioWizard mode="original"/>}/>
    <Route path="request" element={<StudioWizard/>}/>
    <Route path="confirmation" element={<StudioConfirmation/>}/>
  </Route>
  <Route path="search" element={<Search/>}/><Route path="wishlist" element={<Wishlist/>}/><Route path="cart" element={<Cart/>}/><Route element={<ProtectedRoute/>}><Route path="checkout" element={<Checkout/>}/><Route path="account" element={<Account/>}/><Route path="track-order" element={<TrackOrder/>}/></Route>{['about','contact','faqs','shipping','returns','privacy','terms','saree-care','size-guide','cancellation'].map(path=><Route key={path} path={path} element={<InfoPage/>}/>) }<Route path="*" element={<NotFound/>}/></Route>
  <Route path="login" element={<Auth/>}/><Route path="register" element={<Auth/>}/><Route path="forgot-password" element={<Auth/>}/><Route path="reset-password" element={<Auth/>}/><Route path="auth/callback" element={<AuthCallback/>}/><Route path="admin/login" element={<AdminLogin/>}/>
  <Route element={<AdminRoute/>}><Route path="admin" element={<AdminLayout/>}>
    <Route index element={<Navigate to="dashboard" replace/>}/><Route path="dashboard" element={<AdminOverview/>}/>
    <Route path="products" element={<AdminProducts/>}/><Route path="products/:id" element={<AdminProductEditor/>}/><Route path="products/:id/edit" element={<AdminProductEditor/>}/>
    <Route path="categories" element={<AdminCatalog/>}/><Route path="subcategories" element={<AdminCatalog/>}/><Route path="collections" element={<AdminCatalog/>}/><Route path="catalog" element={<Navigate to="/admin/categories" replace/>}/>
    <Route path="inventory" element={<AdminInventory/>}/><Route path="orders" element={<AdminOrders/>}/><Route path="orders/:id" element={<AdminOrders/>}/><Route path="customers" element={<AdminCustomers/>}/>
    {['complete-look','coupons','banners','content','reviews','returns','newsletters','enquiries','audit-logs'].map(path=><Route path={path} element={<AdminWorkspace/>} key={path}/>)}
    <Route path="reports" element={<AdminReports/>}/><Route path="settings" element={<AdminSettings/>}/><Route path="profile" element={<AdminProfile/>}/>
    <Route path="looks" element={<Navigate to="/admin/complete-look" replace/>}/><Route path="marketing" element={<Navigate to="/admin/coupons" replace/>}/><Route path="support" element={<Navigate to="/admin/enquiries" replace/>}/><Route path="audit" element={<Navigate to="/admin/audit-logs" replace/>}/>
  </Route></Route>
 </Routes></motion.div></AnimatePresence></Suspense>}

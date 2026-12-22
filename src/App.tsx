import { lazy, Suspense } from 'react'
import { Navigate, Route, Routes } from 'react-router-dom'
import { Layout } from './components/layout/Layout'
import { ProtectedRoute } from './components/auth/ProtectedRoute'
import { AdminRoute } from './components/auth/AdminRoute'
import { informationRoutes } from './features/business/policies'
import { operations, type OperationalResource } from './pages/admin/vendors/operationalResources'

const Home=lazy(()=>import('./pages/Home')),Catalog=lazy(()=>import('./pages/Catalog')),ProductDetails=lazy(()=>import('./pages/ProductDetails')),Cart=lazy(()=>import('./pages/Cart')),Wishlist=lazy(()=>import('./pages/Wishlist')),CompleteLook=lazy(()=>import('./pages/CompleteLook')),Search=lazy(()=>import('./pages/Search')),Checkout=lazy(()=>import('./pages/Checkout')),Auth=lazy(()=>import('./pages/Auth')),Account=lazy(()=>import('./pages/Account')),CashfreeReturn=lazy(()=>import('./pages/CashfreeReturn')),CustomerOrderDetail=lazy(()=>import('./pages/CustomerOrderDetail')),InfoPage=lazy(()=>import('./pages/InfoPage')),TrackOrder=lazy(()=>import('./pages/TrackOrder')),NotFound=lazy(()=>import('./pages/NotFound')),AuthCallback=lazy(()=>import('./pages/AuthCallback')),AdminLogin=lazy(()=>import('./pages/AdminLogin'))
const AdminOverview=lazy(()=>import('./pages/admin/AdminOverview')),AdminProducts=lazy(()=>import('./pages/admin/AdminProducts')),AdminProductEditor=lazy(()=>import('./pages/admin/AdminProductEditor')),AdminCatalog=lazy(()=>import('./pages/admin/AdminCatalog')),AdminInventory=lazy(()=>import('./pages/admin/AdminInventory')),AdminOrders=lazy(()=>import('./pages/admin/AdminOrders')),AdminCustomers=lazy(()=>import('./pages/admin/AdminCustomers')),AdminWorkspace=lazy(()=>import('./pages/admin/AdminWorkspace')),AdminReports=lazy(()=>import('./pages/admin/AdminReports')),AdminSettings=lazy(()=>import('./pages/admin/AdminSettings')),AdminProfile=lazy(()=>import('./pages/admin/AdminProfile'))

const AdminLogistics=lazy(()=>import('./pages/admin/AdminLogistics'))
const LogisticsOrder=lazy(()=>import('./pages/admin/AdminOrders').then(module=>({default:module.LogisticsOrder})))
const LogisticsReturnRedirect=lazy(()=>import('./pages/admin/AdminLogistics').then(module=>({default:module.LogisticsReturnRedirect})))

const VendorOverview = lazy(() => import('./pages/admin/vendors/VendorOverview'))
const VendorDirectory = lazy(() => import('./pages/admin/vendors/VendorDirectory'))
const VendorEvidence = lazy(() => import('./pages/admin/vendors/VendorEvidence'))
const VendorCategoryRequests = lazy(() => import('./pages/admin/vendors/VendorCategoryRequests'))
const VendorCategoryRequest = lazy(() => import('./pages/admin/vendors/VendorCategoryRequest'))
const VendorDocuments = lazy(() => import('./pages/admin/vendors/VendorDocuments'))
const VendorProfile = lazy(() => import('./pages/admin/vendors/VendorProfile'))

const VendorSettings = lazy(() => import('./pages/admin/vendors/VendorSettings'))
const VendorDatasets = lazy(() => import('./pages/admin/vendors/VendorDatasets'))
const CommercialQuotes = lazy(() => import('./pages/admin/vendors/CommercialQuotes'))
const VendorSettlements = lazy(() => import('./pages/admin/vendors/VendorSettlements'))
const VendorSettlement = lazy(() => import('./pages/admin/vendors/VendorSettlement'))
const SupplierInvoices = lazy(() => import('./pages/admin/vendors/SupplierInvoices'))
const SupplierInvoice = lazy(() => import('./pages/admin/vendors/SupplierInvoice'))
const VendorOperations = lazy(() => import('./pages/admin/vendors/VendorOperations'))
const VendorProductDetail = lazy(() => import('./pages/admin/vendors/VendorOperationalDetail').then(module => ({ default: module.VendorProductDetail })))
const VendorOrderDetail = lazy(() => import('./pages/admin/vendors/VendorOperationalDetail').then(module => ({ default: module.VendorOrderDetail })))
const VendorRecordDetail = lazy(() => import('./pages/admin/vendors/VendorRecordDetail').then(module => ({ default: module.VendorRecordDetail })))
const VendorSupport = lazy(() => import('./pages/admin/vendors/VendorSupport'))
const VendorSupportThread = lazy(() => import('./pages/admin/vendors/VendorSupportThread'))

const StudioLanding = lazy(() => import('./features/custom-studio/StudioLanding'))
const StudioWizard = lazy(() => import('./features/custom-studio/StudioWizard'))
const StudioConfirmation = lazy(() => import('./features/custom-studio/StudioConfirmation'))
const CustomOrderDetail = lazy(() => import('./features/custom-studio/CustomOrders').then((module) => ({ default: module.CustomOrderDetail })))

const StudioAdminOverview = lazy(() => import('./features/studio-management/Queues').then(module => ({ default: module.StudioAdminOverview })))
const StudioAdminQueue = lazy(() => import('./features/studio-management/Queues').then(module => ({ default: module.StudioAdminQueue })))
const StudioAdminRequest = lazy(() => import('./features/studio-management/AdminRequest'))
const StudioAdminCategories = lazy(() => import('./features/studio-management/Configuration').then(module => ({ default: module.StudioAdminCategories })))
const StudioAdminForms = lazy(() => import('./features/studio-management/Configuration').then(module => ({ default: module.StudioAdminForms })))
const StudioAdminSettings = lazy(() => import('./features/studio-management/Configuration').then(module => ({ default: module.StudioAdminSettings })))

const SellerStudio = lazy(() => import('./features/studio-manufacturing/SellerStudio'))
const SellerAccount = lazy(() => import('./features/studio-manufacturing/SellerAccount'))
const StudioManufacturers = lazy(() => import('./features/studio-manufacturing/AdminManufacturing'))

const StudioFinancialReports = lazy(() => import('./features/studio-commerce/AdminCommerce'))

const AdminSeo = lazy(() => import('./features/seo/AdminSeo'))
const AdminLayout = lazy(() => import('./components/admin/AdminLayout').then(module => ({ default: module.AdminLayout })))
const BusinessAdmin = lazy(() => import('./features/business/BusinessAdmin'))
const GrievanceAdmin = lazy(() => import('./features/business/GrievanceAdmin'))

function PageLoader(){return <div className="page-loader" role="status"><span/><span/><span/><p>Preparing the workspace…</p></div>}

export default function App() {
  return <Suspense fallback={<PageLoader/>}><Routes>
  <Route element={<Layout/>}><Route index element={<Home/>}/>{['products','sarees','blouses','jewellery','accessories','saree-essentials','new-arrivals','bestsellers','occasion','fabric'].map(path=><Route key={path} path={path} element={<Catalog/>}/>)}<Route path="categories/:categorySlug" element={<Catalog/>}/><Route path="products/:slug" element={<ProductDetails/>}/><Route path="complete-the-look" element={<CompleteLook/>}/>
  <Route path="custom-studio">
    <Route index element={<StudioLanding/>}/>
    <Route path="customise" element={<StudioWizard mode="existing"/>}/>
    <Route path="create-design" element={<StudioWizard mode="original"/>}/>
    <Route path="request" element={<StudioWizard/>}/>
    <Route path="confirmation" element={<StudioConfirmation/>}/>
  </Route>
  <Route path="search" element={<Search/>}/><Route path="wishlist" element={<Wishlist/>}/><Route path="cart" element={<Cart/>}/><Route element={<ProtectedRoute/>}><Route path="checkout" element={<Checkout/>}/><Route path="payment/return" element={<CashfreeReturn/>}/><Route path="account" element={<Account/>}/><Route path="account/orders/:id" element={<CustomerOrderDetail/>}/><Route path="account/custom-orders/:id" element={<CustomOrderDetail/>}/><Route path="track-order" element={<TrackOrder/>}/><Route path="seller/custom-orders/:section?/:assignment?" element={<SellerStudio/>}/><Route path="custom-requests" element={<SellerStudio/>}/><Route path="seller/account" element={<SellerAccount/>}/></Route>{Object.entries(informationRoutes).flatMap(([path, legacy]) => [
    <Route key={path} path={path} element={<InfoPage/>}/>,
    ...(path === legacy ? [] : [<Route key={legacy} path={legacy} element={<Navigate to={`/${path}`} replace/>}/>]),
  ])}<Route path="*" element={<NotFound/>}/></Route>
  <Route path="login" element={<Auth/>}/><Route path="register" element={<Auth/>}/><Route path="forgot-password" element={<Auth/>}/><Route path="reset-password" element={<Auth/>}/><Route path="auth/callback" element={<AuthCallback/>}/><Route path="admin/login" element={<AdminLogin/>}/>
  <Route element={<AdminRoute/>}><Route path="admin" element={<AdminLayout/>}>
    <Route index element={<Navigate to="dashboard" replace/>}/><Route path="dashboard" element={<AdminOverview/>}/>
    <Route path="products" element={<AdminProducts/>}/><Route path="products/:id" element={<AdminProductEditor/>}/><Route path="products/:id/edit" element={<AdminProductEditor/>}/>
    <Route path="categories" element={<AdminCatalog/>}/><Route path="subcategories" element={<AdminCatalog/>}/><Route path="collections" element={<AdminCatalog/>}/><Route path="catalog" element={<Navigate to="/admin/categories" replace/>}/>
    <Route path="inventory" element={<AdminInventory/>}/><Route path="orders" element={<AdminOrders/>}/><Route path="orders/:id" element={<AdminOrders/>}/><Route path="customers" element={<AdminCustomers/>}/>
    {['complete-look','coupons','banners','content','reviews','payments','newsletters','enquiries','audit-logs'].map(path=><Route path={path} element={<AdminWorkspace key={path}/>} key={path}/>)}
    <Route path="custom-studio">
      <Route index element={<StudioAdminOverview/>}/>
      {(['requests','quotations','designs','production'] as const).map(queue => <Route key={queue} path={queue} element={<StudioAdminQueue queue={queue}/>}/>)}
      <Route path="requests/:id" element={<StudioAdminRequest/>}/>
      <Route path="categories" element={<StudioAdminCategories/>}/>
      <Route path="manufacturers" element={<StudioManufacturers/>}/>
      <Route path="finances" element={<StudioFinancialReports/>}/>
      <Route path="forms" element={<StudioAdminForms/>}/>
      <Route path="settings" element={<StudioAdminSettings/>}/>
    </Route>
    <Route path="vendors">
      <Route index element={<VendorDirectory/>}/>
      <Route path="dashboard" element={<VendorOverview/>}/>
      <Route path="assignments" element={<AdminProducts/>}/>
      <Route path="assignments/:id" element={<VendorRecordDetail kind="assignment"/>}/>
      <Route path="approvals" element={<VendorDirectory reviewQueue/>}/>
      <Route path="documents" element={<VendorDocuments/>}/>
      <Route path="categories" element={<VendorCategoryRequests/>}/>
      <Route path="categories/legacy" element={<VendorEvidence type="categories"/>}/>
      <Route path="categories/:id" element={<VendorCategoryRequest/>}/>
      <Route path="products" element={<VendorDatasets/>}/>
      <Route path="inventory" element={<VendorDatasets inventory/>}/>
      <Route path="quotations" element={<CommercialQuotes/>}/>
      <Route path="quotations/new" element={<CommercialQuotes mode="new"/>}/>
      <Route path="quotations/:id" element={<CommercialQuotes mode="detail"/>}/>
      <Route path="quotations/:id/print/:version" element={<CommercialQuotes mode="print"/>}/>
      <Route path="quotations/legacy" element={<VendorOperations resource="quotations"/>}/>
      <Route path="quotations/legacy/:id" element={<VendorRecordDetail kind="legacy_quotation"/>}/>
      <Route path="vendor-invoices" element={<SupplierInvoices/>}/>
      <Route path="vendor-invoices/new" element={<SupplierInvoices create/>}/>
      <Route path="vendor-invoices/legacy" element={<VendorOperations resource="vendor-invoices"/>}/>
      <Route path="vendor-invoices/:id" element={<SupplierInvoice/>}/>
      <Route path="vendor-invoices/:id/print/:version" element={<SupplierInvoice print/>}/>
      <Route path="settlements" element={<VendorSettlements/>}/>
      <Route path="settlements/new" element={<VendorSettlements create/>}/>
      <Route path="settlements/legacy" element={<VendorOperations resource="settlements"/>}/>
      <Route path="settlements/:id" element={<VendorSettlement/>}/>
      <Route path="settlements/:id/statement" element={<VendorSettlement print="statement"/>}/>
      <Route path="settlements/:id/payment-advice" element={<VendorSettlement print="payment-advice"/>}/>
      {(Object.keys(operations) as OperationalResource[]).filter(resource=>resource!=='quotations'&&resource!=='vendor-invoices'&&resource!=='settlements'&&resource!=='support').map(resource=><Route key={resource} path={resource} element={<VendorOperations resource={resource}/>}/>)}
      <Route path="products/:id" element={<VendorProductDetail/>}/>
      <Route path="orders/:id" element={<VendorOrderDetail/>}/>
      <Route path="returns/:id" element={<VendorRecordDetail kind="return"/>}/>
      <Route path="support" element={<VendorSupport/>}/>
      <Route path="support/new" element={<VendorSupport create/>}/>
      <Route path="support/:id" element={<VendorSupportThread/>}/>
      <Route path="reports" element={<VendorOverview report/>}/>
      <Route path="settings" element={<VendorSettings/>}/>
      <Route path=":id" element={<VendorProfile/>}/>
    </Route>
    <Route path="reports" element={<AdminReports/>}/><Route path="settings" element={<AdminSettings/>}/><Route path="settings/seo" element={<AdminSeo/>}/><Route path="settings/business-legal" element={<BusinessAdmin/>}/><Route path="grievances" element={<GrievanceAdmin/>}/><Route path="profile" element={<AdminProfile/>}/>
    <Route path="shipping" element={<Navigate to="/admin/logistics/settings" replace/>}/>
    <Route path="returns" element={<LogisticsReturnRedirect/>}/>
    <Route path="logistics">
      <Route index element={<Navigate to="overview" replace/>}/>
      <Route path="orders/:id" element={<LogisticsOrder/>}/>
      <Route path="returns" element={<AdminWorkspace key="logistics-returns"/>}/>
      <Route path=":section" element={<AdminLogistics/>}/>
    </Route>
    <Route path="looks" element={<Navigate to="/admin/complete-look" replace/>}/><Route path="marketing" element={<Navigate to="/admin/coupons" replace/>}/><Route path="support" element={<Navigate to="/admin/enquiries" replace/>}/><Route path="audit" element={<Navigate to="/admin/audit-logs" replace/>}/>
  </Route></Route>
 </Routes></Suspense>
}

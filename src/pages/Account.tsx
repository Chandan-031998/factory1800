import { studioCommerce } from '../features/studio-commerce/api'
import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { UserRound, Package, MapPin, Heart, Clock, ShieldCheck, LogOut, RotateCcw, Bell } from 'lucide-react'
import { Link, useNavigate, useSearchParams } from 'react-router-dom'
import { profileService } from '../services/profile'
import { orderService } from '../services/orders'
import { authService } from '../services/auth'
import { useAuth } from '../context/AuthContext'
import { useProductsByIds } from '../hooks/useCatalog'
import { ProductCard } from '../components/products/ProductCard'
import { usePageMeta } from '../hooks/usePageMeta'
import { notificationService } from '../services/notifications'
import { CustomOrdersPanel } from '../features/custom-studio/CustomOrders'
import { manufacturing, manufacturingKey, sellerStudioPath } from '../features/studio-manufacturing/api'
import { isStudioId } from '../features/custom-studio/draft'

const tabs = [['Profile', UserRound], ['Orders', Package], ['My Custom Orders', Package], ['Addresses', MapPin], ['Wishlist', Heart], ['Recently viewed', Clock], ['Returns', RotateCcw], ['Notifications', Bell], ['Security', ShieldCheck]] as const
export default function Account() {
  usePageMeta('My Account', 'Manage your factory1800 account, orders, addresses and security.')
  const [search, setSearch] = useSearchParams()
  const [selected, setSelected] = useState('Profile'), { user } = useAuth(), navigate = useNavigate()
  const vendorAccounts = useQuery({ queryKey: [...manufacturingKey,'vendor-accounts',user?.id],
    queryFn: manufacturing.accounts, enabled: Boolean(user), retry: false })
  const tab = search.get('tab') === 'custom-orders' ? 'My Custom Orders' : selected
  const setTab = (label: string) => {
    setSelected(label)
    if (label === 'My Custom Orders') setSearch({ tab: 'custom-orders' }, { replace: true })
    else if (search.has('tab')) setSearch({}, { replace: true })
  }
  const signOut = async () => { await authService.signOut(); navigate('/') }
  return <div className="page-shell account-page"><header className="simple-page-header"><span>Your factory1800 space</span><h1>My account</h1><p>{user?.email}</p></header><div className="account-layout"><nav>{tabs.map(([label, Icon]) => <button className={tab === label ? 'is-active' : ''} onClick={() => setTab(label)} key={label}><Icon />{label}</button>)}{Boolean(vendorAccounts.data?.length) && <button type="button" onClick={() => navigate(sellerStudioPath)}><Package />Seller Custom Orders</button>}<button onClick={() => void signOut()}><LogOut />Sign out</button></nav><section><h2>{tab}</h2>{tab === 'Profile' && <ProfilePanel />}{tab === 'Orders' && <OrdersPanel />}{tab === 'My Custom Orders' && <CustomOrdersPanel customer={user!.id} />}{tab === 'Addresses' && <AddressesPanel userId={user!.id} />}{tab === 'Wishlist' && <div className="demo-panel"><p>Your saved pieces are available in the dedicated wishlist.</p><Link className="button button--outline" to="/wishlist">Open wishlist</Link></div>}{tab === 'Recently viewed' && <RecentPanel />}{tab === 'Returns' && <ReturnsPanel />}{tab === 'Notifications'&&<NotificationsPanel/>}{tab === 'Security' && <SecurityPanel />}</section></div></div>
}

function ProfilePanel() {
  const client = useQueryClient(), profile = useQuery({ queryKey: ['profile'], queryFn: profileService.getMine })
  const save = useMutation({ mutationFn: profileService.updateMine, onSuccess: () => void client.invalidateQueries({ queryKey: ['profile'] }) })
  if (profile.isLoading) return <p>Loading profile…</p>
  if (profile.isError) return <ErrorState retry={() => void profile.refetch()} />
  return <form className="demo-panel" onSubmit={(event) => { event.preventDefault(); const data = new FormData(event.currentTarget); save.mutate({ full_name: String(data.get('name')), phone: String(data.get('phone')) || null, marketing_consent: data.get('marketing') === 'on' }) }}><label>Full name<input name="name" defaultValue={profile.data?.full_name ?? ''} required /></label><label>Phone<input name="phone" defaultValue={profile.data?.phone ?? ''} /></label><label className="checkbox"><input name="marketing" type="checkbox" defaultChecked={profile.data?.marketing_consent} /> Receive product and styling updates</label><button className="button button--primary" disabled={save.isPending}>{save.isPending ? 'Saving…' : 'Save profile'}</button><small role="status">{save.isSuccess ? 'Profile saved.' : save.error?.message}</small></form>
}

function OrdersPanel() {
  const client = useQueryClient()
  const orders = useQuery({ queryKey:['orders'], queryFn:orderService.listMine })
  const cancel = useMutation({ mutationFn:orderService.cancel,onSuccess:() => void client.invalidateQueries({queryKey:['orders']}) })
  const invoice = useMutation({ mutationFn:orderService.invoice,onSuccess:url => window.open(url,'_blank','noopener') })
  const transactionDocument = useMutation({
    mutationFn:({kind,id,reference}:{kind:'storefront-receipt'|'storefront-refund';id:string;reference:string}) =>
      studioCommerce.document(kind,id,reference),
  })
  if (orders.isError) return <ErrorState retry={() => void orders.refetch()} />
  if (!orders.data?.length) return <div className="empty-state"><Package/><h3>No orders yet</h3><p>Your confirmed purchases will appear here.</p></div>
  return <><div className="account-list">{orders.data.map(order => {
    const refundable = ['refunded','partially_refunded'].includes(order.payment_status)
    const paid = order.payment_status === 'paid' || refundable
    return <article key={order.id}><strong>{order.order_number}</strong>
      <span>{new Date(order.created_at).toLocaleDateString('en-IN')} · {order.status}</span>
      <b>₹{(order.total_paise / 100).toLocaleString('en-IN')}</b>
      <div><Link className="text-link" to="/track-order">Track</Link>
        {['confirmed','processing'].includes(order.status) && <button className="text-link" onClick={() => cancel.mutate(order.id)}>Cancel</button>}
        {['confirmed','processing','packed','shipped','out_for_delivery','delivered','return_requested','returned'].includes(order.status) &&
          <button className="text-link" disabled={invoice.isPending} onClick={() => invoice.mutate(order.id)}>Invoice</button>}
        {paid && <button className="text-link" disabled={transactionDocument.isPending} onClick={() => transactionDocument.mutate({
          kind:'storefront-receipt',id:order.id,reference:order.order_number,
        })}>Payment receipt</button>}
        {refundable && <button className="text-link" disabled={transactionDocument.isPending} onClick={() => transactionDocument.mutate({
          kind:'storefront-refund',id:order.id,reference:order.order_number,
        })}>Refund record</button>}
      </div>
    </article>
  })}</div>
    {(transactionDocument.error || invoice.error) && <p role="alert">{(transactionDocument.error ?? invoice.error)?.message}</p>}
  </>
}

function AddressesPanel({ userId }: { userId: string }) {
  const client = useQueryClient(), addresses = useQuery({ queryKey: ['addresses'], queryFn: profileService.addresses })
  const save = useMutation({ mutationFn: profileService.saveAddress, onSuccess: () => void client.invalidateQueries({ queryKey: ['addresses'] }) })
  return <><div className="account-list">{addresses.data?.map((address) => <article key={address.id}><strong>{address.label}{address.is_default ? ' · Default' : ''}</strong><span>{address.recipient_name}, {address.line1}, {address.city} {address.postal_code}</span></article>)}</div><form className="demo-panel" onSubmit={(event) => { event.preventDefault(); const data = new FormData(event.currentTarget); save.mutate({ user_id: userId, label: String(data.get('label') || 'Home'), recipient_name: String(data.get('name')), phone: String(data.get('phone')) || null, line1: String(data.get('line1')), city: String(data.get('city')), state: String(data.get('state')), postal_code: String(data.get('postal')), country_code: 'IN', is_default: data.get('default') === 'on' }) }}><h3>Add an address</h3><label>Label<input name="label" defaultValue="Home" /></label><label>Recipient name<input name="name" required /></label><label>Phone<input name="phone" /></label><label>Address<input name="line1" required /></label><label>City<input name="city" required /></label><label>State<input name="state" required /></label><label>PIN code<input name="postal" pattern="[0-9]{6}" required /></label><label className="checkbox"><input name="default" type="checkbox" /> Make default shipping address</label><button className="button button--primary" disabled={save.isPending}>Save address</button><small role="status">{save.isSuccess ? 'Address saved.' : save.error?.message}</small></form></>
}

function RecentPanel() {
  const recent = useQuery({ queryKey: ['recent-products'], queryFn: profileService.recentIds }), products = useProductsByIds(recent.data ?? [])
  if (recent.isError || products.isError) return <ErrorState retry={() => { void recent.refetch(); void products.refetch() }} />
  if (!products.data?.length) return <div className="empty-state"><Clock /><h3>No recently viewed pieces</h3></div>
  return <div className="product-grid account-products">{products.data.map((product) => <ProductCard key={product.id} product={product} />)}</div>
}

function ReturnsPanel() {
  const client=useQueryClient(),orders=useQuery({queryKey:['orders'],queryFn:orderService.listMine}),returns=useQuery({queryKey:['returns'],queryFn:orderService.listReturns})
  const create=useMutation({mutationFn:orderService.requestReturn,onSuccess:()=>void client.invalidateQueries({queryKey:['returns']})})
  const requests=(returns.data??[]) as Array<{id:string;order_id:string;reason:string;status:string}>
  return <><div className="account-list">{requests.map((request)=><article key={request.id}><strong>{request.reason}</strong><span>Order {request.order_id} · {request.status}</span></article>)}</div><form className="demo-panel" onSubmit={(event)=>{event.preventDefault();const data=new FormData(event.currentTarget);create.mutate({order_id:String(data.get('order')),type:String(data.get('type')) as 'return'|'exchange',reason:String(data.get('reason')),details:String(data.get('details')||''),files:[...((data.get('evidence') as File)?.size?[data.get('evidence') as File]:[])]})}}><h3>Request a return or exchange</h3><label>Delivered order<select name="order" required><option value="">Select an order</option>{orders.data?.filter((order)=>order.status==='delivered').map((order)=><option value={order.id} key={order.id}>{order.order_number}</option>)}</select></label><label>Request type<select name="type"><option value="return">Return</option><option value="exchange">Exchange</option></select></label><label>Reason<input name="reason" minLength={3} required/></label><label>Details<textarea name="details" rows={4}/></label><label>Supporting image (optional)<input name="evidence" type="file" accept="image/jpeg,image/png,image/webp"/></label><button className="button button--primary" disabled={create.isPending}>Submit request</button><small role={create.isError?'alert':'status'}>{create.isSuccess?'Request submitted for review.':create.error?.message}</small></form></>
}

function SecurityPanel() {
  const [message, setMessage] = useState(''), [error, setError] = useState(''), [busy, setBusy] = useState(false)
  return <form className="demo-panel" onSubmit={async (event) => { event.preventDefault(); setBusy(true); setError(''); const password = String(new FormData(event.currentTarget).get('password')); if (password.length < 8) { setError('Use at least eight characters.'); setBusy(false); return } const result = await authService.updatePassword(password); setBusy(false); if (result.error) setError(result.error.message); else setMessage('Password changed successfully.') }}><h3>Change password</h3><label>New password<input name="password" type="password" minLength={8} autoComplete="new-password" required /></label><button className="button button--primary" disabled={busy}>{busy ? 'Updating…' : 'Change password'}</button><small role={error ? 'alert' : 'status'}>{error || message}</small></form>
}
function NotificationsPanel() {
  const client=useQueryClient()
  const query=useQuery({queryKey:['notifications'],queryFn:notificationService.list})
  const read=useMutation({mutationFn:notificationService.markRead,onSuccess:()=>void client.invalidateQueries({queryKey:['notifications']})})
  if(query.isError)return <ErrorState retry={()=>void query.refetch()}/>
  return <div className="account-list">{query.data?.length?query.data.map((item)=>{
    const data=item.data
    const studioId=String(item.type??'').startsWith('studio.')&&data&&typeof data==='object'&&!Array.isArray(data)
      ? String(data.customisation_request_id??'') : null
    const audience=data&&typeof data==='object'&&!Array.isArray(data)?data.audience:null
    const vendorId=data&&typeof data==='object'&&!Array.isArray(data)?data.vendor_id:null
    const link=audience==='admin'? `/admin/custom-studio/requests/${studioId}`
      : audience==='vendor'&&typeof vendorId==='string'&&isStudioId(vendorId)? `${sellerStudioPath}?vendor=${vendorId}` : `/account/custom-orders/${studioId}`
    return <article key={item.id}><strong>{String(item.title??'Update')}</strong><span>{String(item.body??'')}</span>
      <small>{new Date(String(item.created_at??'')).toLocaleString('en-IN')}</small>
      {isStudioId(studioId)&&<Link className="text-link" to={link}>Open custom request</Link>}
      {!item.read_at&&<button className="text-link" onClick={()=>read.mutate(item.id)}>Mark as read</button>}
    </article>
  }):<div className="empty-state"><Bell/><h3>No notifications</h3></div>}</div>
}
function ErrorState({ retry }: { retry: () => void }) { return <div className="empty-state"><h3>We couldn’t load this information.</h3><button className="button button--outline" onClick={retry}>Retry</button></div> }

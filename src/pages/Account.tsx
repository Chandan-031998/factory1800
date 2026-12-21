import { studioCommerce } from '../features/studio-commerce/api'
import { useState, type FormEvent, type ReactNode } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { UserRound, Package, MapPin, Heart, Clock, ShieldCheck, LogOut, RotateCcw, Bell, type LucideIcon } from 'lucide-react'
import { Link, useNavigate, useSearchParams } from 'react-router-dom'
import { profileService } from '../services/profile'
import { coreFulfilment, fulfilmentLabel } from '../services/coreFulfilment'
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
import '../styles/account.css'

const tabs = [['Profile', UserRound], ['Orders', Package], ['My Custom Orders', Package], ['Addresses', MapPin], ['Wishlist', Heart], ['Recently viewed', Clock], ['Returns', RotateCcw], ['Notifications', Bell], ['Security', ShieldCheck]] as const
export default function Account() {
  usePageMeta('My Account', 'Manage your factory1800 account, orders, addresses and security.')
  const [search, setSearch] = useSearchParams()
  const [selected, setSelected] = useState('Profile'), { user } = useAuth(), navigate = useNavigate()
  const vendorAccounts = useQuery({ queryKey: [...manufacturingKey,'vendor-accounts',user?.id],
    queryFn: manufacturing.accounts, enabled: Boolean(user), retry: false })
  const tab = search.get('tab')==='custom-orders'?'My Custom Orders':search.get('tab')==='returns'?'Returns':
    search.get('tab')==='orders'?'Orders':selected
  const setTab = (label: string) => {
    setSelected(label)
    if (label === 'My Custom Orders') setSearch({ tab: 'custom-orders' }, { replace: true })
    else if (label==='Orders'||label==='Returns') setSearch({tab:label.toLowerCase()},{replace:true})
    else if (search.has('tab')) setSearch({}, { replace: true })
  }
  const signOut=useMutation({mutationFn:async()=>{
    const {error}=await authService.signOut()
    if(error)throw new Error(error.message)
  },onSuccess:()=>navigate('/')})
  return (
    <div className="shell account-page">
      <header className="account-heading">
        <h1>My account</h1>
        <p>{user?.email}</p>
      </header>
      <div className="account-workspace">
        <div className="account-sidebar">
          <nav className="account-navigation" aria-label="My account">
            {tabs.map(([label, Icon]) => (
              <button type="button" aria-current={tab === label ? 'true' : undefined} onClick={() => setTab(label)} key={label}>
                <Icon aria-hidden="true" />{label}
              </button>
            ))}
          </nav>
          <label className="account-field account-section-picker">
            Account section
            <select value={tab} onChange={(event) => setTab(event.target.value)}>
              {tabs.map(([label]) => <option key={label}>{label}</option>)}
            </select>
          </label>
          <div className="account-session-actions">
            {Boolean(vendorAccounts.data?.length) && <Link to={sellerStudioPath}><Package aria-hidden="true" />Seller Custom Orders</Link>}
            <button type="button" disabled={signOut.isPending} onClick={()=>signOut.mutate()}><LogOut aria-hidden="true" />Sign out</button>
          </div>
        </div>
        <section className="account-content" aria-labelledby="account-section-title">
          {signOut.error&&<p role="alert">{signOut.error.message}</p>}
          <h2 id="account-section-title">{tab}</h2>
          {tab === 'Profile' && <ProfilePanel />}
          {tab === 'Orders' && <OrdersPanel />}
          {tab === 'My Custom Orders' && <CustomOrdersPanel customer={user!.id} />}
          {tab === 'Addresses' && <AddressesPanel userId={user!.id} />}
          {tab === 'Wishlist' && (
            <AccountEmpty icon={Heart} title="Your saved pieces">
              <Link className="button button--outline" to="/wishlist">Open wishlist</Link>
            </AccountEmpty>
          )}
          {tab === 'Recently viewed' && <RecentPanel />}
          {tab === 'Returns' && <ReturnsPanel />}
          {tab === 'Notifications' && <NotificationsPanel />}
          {tab === 'Security' && <SecurityPanel />}
        </section>
      </div>
    </div>
  )
}

function FormActions({ label, pending, message, error }: {
  label: string; pending: boolean; message?: string; error?: string
}) {
  return <div className="account-form-actions">
    <button className="button button--primary" disabled={pending}>{label}</button>
    <span className={error ? 'account-error' : undefined} role={error ? 'alert' : 'status'}>{error || message}</span>
  </div>
}

function AccountEmpty({ icon: Icon, title, children }: { icon: LucideIcon; title: string; children?: ReactNode }) {
  return <div className="account-empty">
    <Icon aria-hidden="true" />
    <h3>{title}</h3>
    {children}
  </div>
}

function ProfilePanel() {
  const client = useQueryClient()
  const profile = useQuery({ queryKey: ['profile'], queryFn: profileService.getMine })
  const save = useMutation({ mutationFn: profileService.updateMine, onSuccess: () => void client.invalidateQueries({ queryKey: ['profile'] }) })
  if (profile.isPending) return <p role="status">Loading profile…</p>
  if (profile.isError) return <ErrorState retry={() => void profile.refetch()} />

  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const data = new FormData(event.currentTarget)
    save.mutate({
      full_name: String(data.get('name')),
      phone: String(data.get('phone')) || null,
      marketing_consent: data.get('marketing') === 'on',
    })
  }

  return <form className="account-form" onSubmit={submit}>
    <div className="account-fields">
      <label className="account-field">Full name<input name="name" autoComplete="name" defaultValue={profile.data?.full_name ?? ''} required /></label>
      <label className="account-field">Phone (optional)<input name="phone" type="tel" autoComplete="tel" defaultValue={profile.data?.phone ?? ''} /></label>
    </div>
    <label className="account-checkbox"><input name="marketing" type="checkbox" defaultChecked={profile.data?.marketing_consent} />Receive product and styling updates</label>
    <FormActions label={save.isPending ? 'Saving…' : 'Save profile'} pending={save.isPending} message={save.isSuccess ? 'Profile saved.' : undefined} error={save.error?.message} />
  </form>
}

function OrdersPanel() {
  const client = useQueryClient()
  const orders = useQuery({ queryKey:['orders'], queryFn:orderService.listMine })
  const progress = useQuery({queryKey:['core-order-progress',orders.data?.map(order=>order.id)],
    queryFn:()=>coreFulfilment.myProgress(orders.data?.map(order=>order.id)??[]),
    enabled:Boolean(orders.data?.length),retry:false})
  const cancel = useMutation({ mutationFn:orderService.cancel,onSuccess:() => {
    void client.invalidateQueries({queryKey:['orders']})
    void client.invalidateQueries({queryKey:['core-order-progress']})
  } })
  const invoice = useMutation({ mutationFn:orderService.invoice,onSuccess:url => window.open(url,'_blank','noopener') })
  const transactionDocument = useMutation({
    mutationFn:({kind,id,reference}:{kind:'storefront-receipt'|'storefront-refund';id:string;reference:string}) =>
      studioCommerce.document(kind,id,reference),
  })
  if (orders.isError) return <ErrorState retry={() => void orders.refetch()} />
  if (orders.isPending) return <p role="status">Loading orders…</p>
  if (!orders.data.length) return <AccountEmpty icon={Package} title="No orders yet">
    <Link className="button button--outline" to="/products">Browse the collection</Link>
  </AccountEmpty>
  return <><div className="account-list">{orders.data.map(order => {
    const milestone=progress.data?.[order.id]
    const refundable = ['refunded','partially_refunded'].includes(order.payment_status)
    const paid = order.payment_status === 'paid' || refundable
    return <article key={order.id}>
      <div className="account-item-heading">
        <div><strong>{order.order_number}</strong><p>{new Date(order.created_at).toLocaleDateString('en-IN')} · <span className="account-item-status">{milestone?fulfilmentLabel(milestone.stage):order.status.replaceAll('_', ' ')}</span></p></div>
        <b>₹{(order.total_paise / 100).toLocaleString('en-IN')}</b>
      </div>
      <div className="account-item-actions"><Link className="text-link" to={`/account/orders/${order.id}`}>Order details</Link><Link className="text-link" to={`/track-order?number=${encodeURIComponent(order.order_number)}`}>Track</Link>
        {(milestone?.can_cancel??['confirmed','processing'].includes(order.status)) && <button className="text-link" disabled={cancel.isPending} onClick={() => cancel.mutate(order.id)}>Cancel</button>}
        {['shipped','out_for_delivery','delivered','return_requested','returned'].includes(order.status) ||
          (!milestone&&['confirmed','processing','packed'].includes(order.status)) ?
          <button className="text-link" disabled={invoice.isPending} onClick={() => invoice.mutate(order.id)}>Invoice</button> : null}
        {paid && <button className="text-link" disabled={transactionDocument.isPending} onClick={() => transactionDocument.mutate({
          kind:'storefront-receipt',id:order.id,reference:order.order_number,
        })}>Payment receipt</button>}
        {refundable && <button className="text-link" disabled={transactionDocument.isPending} onClick={() => transactionDocument.mutate({
          kind:'storefront-refund',id:order.id,reference:order.order_number,
        })}>Refund record</button>}
      </div>
    </article>
  })}</div>
    {(transactionDocument.error || invoice.error || cancel.error) && <p className="account-error" role="alert">{(transactionDocument.error ?? invoice.error ?? cancel.error)?.message}</p>}
  </>
}

function AddressesPanel({userId}:{userId:string}) {
  const client=useQueryClient()
  const key=['addresses',userId]
  const addresses=useQuery({queryKey:key,queryFn:profileService.addresses})
  const [editing,setEditing]=useState<string|null>(null)
  const [deleteId,setDeleteId]=useState<string|null>(null)
  const current=addresses.data?.find(address=>address.id===editing)
  const refresh=()=>client.invalidateQueries({queryKey:key})
  const save=useMutation({mutationFn:profileService.saveAddress,onSuccess:async()=>{
    await refresh()
    setEditing(null)
  }})
  const change=useMutation({
    mutationFn:({id,action}:{id:string;action:'delete'|'make_default'})=>profileService.addressAction(id,action),
    onSuccess:async(_data,{id})=>{await refresh();setDeleteId(null);if(editing===id)setEditing(null)},
  })
  const busy=save.isPending||change.isPending
  function submit(event:FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const form=event.currentTarget
    const data=new FormData(form)
    save.mutate({
      id:editing??undefined,label:String(data.get('label')||'Home'),recipient_name:String(data.get('name')),
      phone:String(data.get('phone'))||null,line1:String(data.get('line1')),line2:String(data.get('line2'))||null,
      city:String(data.get('city')),state:String(data.get('state')),postal_code:String(data.get('postal')),
      country_code:'IN',is_default:data.get('default')==='on',
    },{onSuccess:()=>form.reset()})
  }
  return <>
    {addresses.isPending&&<p role="status">Loading saved addresses…</p>}
    {addresses.isError&&<ErrorState retry={()=>void addresses.refetch()}/>}
    {Boolean(addresses.data?.length)&&<div className="account-list account-addresses">
      {addresses.data?.map(address=><article key={address.id}>
        <div className="account-item-heading"><strong>{address.label}</strong>
          {address.is_default&&<span className="account-address-default">Default</span>}</div>
        <p>{address.recipient_name}</p><p>{address.line1}{address.line2&&`, ${address.line2}`}</p>
        <p>{address.city}, {address.state} {address.postal_code}</p>
        {address.phone&&<p>{address.phone}</p>}
        <div className="account-item-actions">
          <button className="text-link" disabled={busy} onClick={()=>{save.reset();setEditing(address.id)}}>Edit {address.label}</button>
          {!address.is_default&&<button className="text-link" disabled={busy} onClick={()=>change.mutate({id:address.id,action:'make_default'})}>Make default</button>}
          <button className="text-link" disabled={busy} onClick={()=>setDeleteId(address.id)}>Delete {address.label}</button>
        </div>
        {deleteId===address.id&&<div className="account-item-actions">
          <button className="button button--outline" disabled={busy} onClick={()=>change.mutate({id:address.id,action:'delete'})}>Confirm delete</button>
          <button className="text-link" onClick={()=>setDeleteId(null)}>Keep address</button>
        </div>}
      </article>)}
    </div>}
    {change.error&&<p role="alert" className="account-error">{change.error.message}</p>}
    <form key={editing??'new'} className="account-form" onSubmit={submit}>
      <h3>{editing?'Edit address':'Add an address'}</h3>
      <div className="account-fields">
        <label className="account-field">Address label<input name="label" maxLength={80} defaultValue={current?.label??'Home'}/></label>
        <label className="account-field">Recipient name<input name="name" autoComplete="shipping name" defaultValue={current?.recipient_name} required/></label>
        <label className="account-field account-field--wide">Street address<input name="line1" autoComplete="shipping address-line1" defaultValue={current?.line1} required/></label>
        <label className="account-field account-field--wide">Address line 2<input name="line2" autoComplete="shipping address-line2" defaultValue={current?.line2??''}/></label>
        <label className="account-field">City<input name="city" autoComplete="shipping address-level2" defaultValue={current?.city} required/></label>
        <label className="account-field">State<input name="state" autoComplete="shipping address-level1" defaultValue={current?.state} required/></label>
        <label className="account-field">PIN code<input name="postal" inputMode="numeric" autoComplete="shipping postal-code" pattern="[1-9][0-9]{5}" title="Enter a six-digit Indian PIN code" defaultValue={current?.postal_code} required/></label>
        <label className="account-field">Phone (optional)<input name="phone" type="tel" autoComplete="shipping tel" defaultValue={current?.phone??''}/></label>
        <label className="account-field">Country<input value="India" readOnly/></label>
      </div>
      <label className="account-checkbox"><input name="default" type="checkbox" defaultChecked={current?.is_default} disabled={current?.is_default}/>Make default shipping address</label>
      <FormActions label={busy?'Saving…':'Save address'} pending={busy} message={save.isSuccess?'Address saved.':undefined} error={save.error?.message}/>
      {editing&&<button type="button" className="text-link" disabled={busy} onClick={()=>setEditing(null)}>Cancel edit</button>}
    </form>
  </>
}

function RecentPanel() {
  const recent = useQuery({ queryKey: ['recent-products'], queryFn: profileService.recentIds }), products = useProductsByIds(recent.data ?? [])
  if (recent.isError || products.isError) return <ErrorState retry={() => { void recent.refetch(); void products.refetch() }} />
  if (recent.isPending || products.isLoading) return <p role="status">Loading recently viewed pieces…</p>
  if (!products.data?.length) return <AccountEmpty icon={Clock} title="No recently viewed pieces">
    <Link className="button button--outline" to="/products">Browse the collection</Link>
  </AccountEmpty>
  return <div className="product-grid account-products">{products.data.map((product) => <ProductCard key={product.id} product={product} />)}</div>
}

function ReturnsPanel() {
  const client=useQueryClient(),orders=useQuery({queryKey:['orders'],queryFn:orderService.listMine}),returns=useQuery({queryKey:['returns'],queryFn:orderService.listReturns})
  const [params]=useSearchParams()
  const [selectedOrder,setSelectedOrder]=useState(params.get('order')??'')
  const options=useQuery({queryKey:['return-options',selectedOrder],queryFn:()=>coreFulfilment.returnOptions(selectedOrder),
    enabled:Boolean(selectedOrder),retry:false})
  const create=useMutation({mutationFn:orderService.requestReturn,onSuccess:()=>{
    void client.invalidateQueries({queryKey:['returns']})
    void client.invalidateQueries({queryKey:['orders']})
  }})
  const requests=(returns.data??[]) as Array<{id:string;order_id:string;reason:string;status:string;
    reverse_carrier?:string;reverse_tracking_reference?:string;reverse_scheduled_at?:string;reverse_picked_up_at?:string;refund_status?:string}>
  const delivered = orders.data?.filter((order) => order.status === 'delivered') ?? []

  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const form = event.currentTarget
    const data = new FormData(form)
    if (options.isPending || options.isError) return
    const evidence = data.get('evidence')
    const items=options.data ? Object.fromEntries(options.data
      .map(item=>[item.id,Number(data.get(item.id))]).filter(([,quantity])=>Number(quantity)>0)) : undefined
    create.mutate({
      order_id: String(data.get('order')),
      type: String(data.get('type')) as 'return' | 'exchange',
      reason: String(data.get('reason')),
      details: String(data.get('details') || ''),
      items,
      files: evidence instanceof File && evidence.size ? [evidence] : [],
    }, { onSuccess: () => {form.reset();setSelectedOrder('')} })
  }

  return <>
    {returns.isPending && <p role="status">Loading return requests…</p>}
    {returns.isError && <ErrorState retry={() => void returns.refetch()} />}
    {requests.length > 0 && <div className="account-list">
      {requests.map((request) => <article key={request.id}>
        <strong>{request.reason}</strong>
        <p>Order {orders.data?.find((order) => order.id === request.order_id)?.order_number ?? request.order_id} · <span className="account-item-status">{request.status.replaceAll('_', ' ')}</span></p>
        {request.reverse_scheduled_at&&<p>{request.reverse_picked_up_at?'Collected':'Pickup scheduled'} · {new Date(request.reverse_picked_up_at??request.reverse_scheduled_at).toLocaleString('en-IN')}
          {request.reverse_carrier&&` · ${request.reverse_carrier}`}{request.reverse_tracking_reference&&` · ${request.reverse_tracking_reference}`}</p>}
        {request.refund_status==='refunded'&&<p>Refund recorded</p>}
      </article>)}
    </div>}
    {orders.isPending ? <p role="status">Loading delivered orders…</p> : orders.isError ? (
      <ErrorState retry={() => void orders.refetch()} />
    ) : delivered.length === 0 ? (
      <AccountEmpty icon={RotateCcw} title="No delivered orders yet">
        <p>You can request a return or exchange after your order is delivered.</p>
        <Link className="text-link" to="/return-refund-policy">View the returns policy</Link>
      </AccountEmpty>
    ) : (
      <form className="account-form" onSubmit={submit}>
        <h3>Request a return or exchange</h3>
        <div className="account-fields">
          <label className="account-field">Delivered order<select name="order" value={selectedOrder} onChange={event=>setSelectedOrder(event.target.value)} required>
            <option value="">Select an order</option>
            {delivered.map((order) => <option value={order.id} key={order.id}>{order.order_number}</option>)}
          </select></label>
          {selectedOrder&&options.isPending&&<p role="status">Checking eligible items…</p>}
          {options.error&&<p role="alert">{options.error.message}</p>}
          {options.data===null&&<label className="account-field">Request type<select name="type">
            <option value="return">Return</option><option value="exchange">Exchange</option>
          </select></label>}
          {options.data?.filter(item=>item.available>0).map(item=><label className="account-field" key={item.id}>
            {item.product}{item.variant&&` · ${item.variant}`} (up to {item.available})
            <input name={item.id} type="number" min="0" max={item.available} defaultValue="0"/>
          </label>)}
          <label className="account-field account-field--wide">Reason<input name="reason" minLength={3} required /></label>
          <label className="account-field account-field--wide">Details (optional)<textarea name="details" rows={4} /></label>
          <label className="account-field account-field--wide">Supporting image (optional)<input name="evidence" type="file" accept="image/jpeg,image/png,image/webp" /></label>
        </div>
        <FormActions label={create.isPending ? 'Submitting…' : 'Submit request'} pending={create.isPending||Boolean(selectedOrder&&(options.isPending||options.isError))} message={create.isSuccess ? 'Request submitted for review.' : undefined} error={create.error?.message} />
      </form>
    )}
  </>
}

function SecurityPanel() {
  const update = useMutation({
    mutationFn: async (password: string) => {
      const { error } = await authService.updatePassword(password)
      if (error) throw error
    },
  })

  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const form = event.currentTarget
    update.mutate(String(new FormData(form).get('password')), { onSuccess: () => form.reset() })
  }

  return <form className="account-form" onSubmit={submit}>
    <h3>Change password</h3>
    <div className="account-fields">
      <label className="account-field">
        New password
        <input name="password" type="password" minLength={8} autoComplete="new-password" aria-describedby="account-password-hint" required />
        <small id="account-password-hint">Use at least eight characters.</small>
      </label>
    </div>
    <FormActions label={update.isPending ? 'Updating…' : 'Change password'} pending={update.isPending} message={update.isSuccess ? 'Password changed successfully.' : undefined} error={update.error?.message} />
  </form>
}

function NotificationsPanel() {
  const client=useQueryClient()
  const query=useQuery({queryKey:['notifications'],queryFn:notificationService.list})
  const read=useMutation({mutationFn:notificationService.markRead,onSuccess:()=>void client.invalidateQueries({queryKey:['notifications']})})
  if (query.isPending) return <p role="status">Loading notifications…</p>
  if (query.isError) return <ErrorState retry={() => void query.refetch()} />
  if (!query.data.length) return <AccountEmpty icon={Bell} title="No notifications yet" />
  return <><div className="account-list">{query.data.map((item)=>{
    const data=item.data
    const studioId=String(item.type??'').startsWith('studio.')&&data&&typeof data==='object'&&!Array.isArray(data)
      ? String(data.customisation_request_id??'') : null
    const audience=data&&typeof data==='object'&&!Array.isArray(data)?data.audience:null
    const vendorId=data&&typeof data==='object'&&!Array.isArray(data)?data.vendor_id:null
    const link=audience==='admin'? `/admin/custom-studio/requests/${studioId}`
      : audience==='vendor'&&typeof vendorId==='string'&&isStudioId(vendorId)? `${sellerStudioPath}?vendor=${vendorId}&request=${studioId}` : `/account/custom-orders/${studioId}`
    return <article key={item.id}><strong>{String(item.title??'Update')}</strong><span>{String(item.body??'')}</span>
      <small>{new Date(String(item.created_at??'')).toLocaleString('en-IN')}</small>
      <div className="account-item-actions">
        {isStudioId(studioId) && <Link className="text-link" to={link}>Open custom request</Link>}
        {!item.read_at && <button className="text-link" disabled={read.isPending} onClick={() => read.mutate(item.id)}>Mark as read</button>}
      </div>
    </article>
  })}</div>{read.error && <p className="account-error" role="alert">{read.error.message}</p>}</>
}
function ErrorState({ retry }: { retry: () => void }) { return <AccountEmpty icon={RotateCcw} title="We couldn’t load this information."><button className="button button--outline" onClick={retry}>Retry</button></AccountEmpty> }

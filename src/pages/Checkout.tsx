import { Navigate, useNavigate } from 'react-router-dom'
import { localDelivery } from '../services/localDelivery'
import { cashfree } from '../services/cashfree'
import { newRequestId } from '../lib/requestId'
import { DirectSeller, OrderSeller } from '../features/business/Identity'
import { useBusiness } from '../features/business/settings'
import { useRef, useState } from 'react'
import { Check } from 'lucide-react'
import { useMutation, useQuery } from '@tanstack/react-query'
import { formatPrice } from '../lib/format'
import { useShopStore } from '../store/useShopStore'
import { usePageMeta } from '../hooks/usePageMeta'
import { useProductsByIds } from '../hooks/useCatalog'
import { CheckoutConflict, orderService, type ShippingAddress } from '../services/orders'
import { profileService } from '../services/profile'
import { cartService } from '../services/cart'
import { useAuth } from '../context/AuthContext'
import { formatDeliveryWindow, isTodayDelivery, sameDay, type DeliveryPromise } from '../services/sameDay'

export default function Checkout(){
  const { identity } = useBusiness()
  const navigate=useNavigate()
  const [payment,setPayment]=useState<'cod'|'cashfree'>('cod')
  usePageMeta('Checkout','Confirm your shipping details and place your factory1800 order.')
  const{user}=useAuth(),{cart,clearCart,couponCode,bundleId}=useShopStore(),products=useProductsByIds(cart.map(item=>item.productId).filter(Boolean)),addresses=useQuery({queryKey:['addresses',user?.id],queryFn:profileService.addresses}),methods=useQuery({queryKey:['shipping-methods'],queryFn:cartService.shippingMethods}),[selectedMethod,setMethod]=useState(''),[selected,setSelected]=useState('new'),[billingSame,setBillingSame]=useState(true),[confirmed,setConfirmed]=useState<{id:string;reference:string}>(),[errors,setErrors]=useState<Record<string,string>>({})
  const method=methods.data?.some(entry=>entry.code===selectedMethod)?selectedMethod:methods.data?.[0]?.code??'standard'
  const capabilities=useQuery({queryKey:['cashfree-capabilities',user?.id,method,cart],queryFn:()=>cashfree.capabilities(method),enabled:Boolean(user),retry:false})
  const online=capabilities.data?.online===true&&!bundleId
  const cod=useQuery({queryKey:['checkout-cod-enabled'],queryFn:localDelivery.codEnabled,enabled:Boolean(user),retry:false})
  const selectedPayment=online&&(payment==='cashfree'||cod.data!==true)?'cashfree':cod.data===true?'cod':null
  const [enteredDestination,setEnteredDestination]=useState({city:'',state:'',postal_code:''})
  const destination=selected==='new'?enteredDestination:addresses.data?.find(address=>address.id===selected)
  const {city='',state='',postal_code:pin=''}=destination??{}
  const complete=Boolean(city.trim()&&state.trim()&&/^[1-9]\d{5}$/.test(pin))
  const [chosenWindow,setWindow]=useState<DeliveryPromise|null>(null)
  const deliveryOffer=useQuery({
    queryKey:['checkout-delivery-window',user?.id,method,city,state,pin,cart,couponCode,bundleId],
    queryFn:()=>sameDay.checkout(method,{city,state,postal_code:pin},couponCode,bundleId),
    enabled:Boolean(user&&online&&cart.length&&complete),retry:false,refetchInterval:15_000,
  })
  const advertised=online&&!deliveryOffer.isError?deliveryOffer.data:null
  const offered=advertised?.delivery_promise
  const accepted=chosenWindow&&offered&&chosenWindow.lane_id===offered.lane_id
    &&chosenWindow.starts_at===offered.starts_at&&chosenWindow.ends_at===offered.ends_at?advertised:null
  const windowUnavailable=Boolean(chosenWindow&&!accepted)
  const quote=useQuery({queryKey:['checkout-quote',user?.id,cart,couponCode,bundleId,method,city,state,pin],
    queryFn:()=>cartService.quote(couponCode,method,bundleId,complete?{city,state,postal_code:pin}:undefined),
    enabled:Boolean(cart.length),retry:false,placeholderData:previous=>previous})

  const displayedQuote=accepted??quote.data
  const checkoutBusy=quote.isFetching||(Boolean(chosenWindow)&&deliveryOffer.isFetching)
  const coverage=useQuery({
    queryKey:['checkout-local-delivery',user?.id,method,city,state,pin,selectedPayment],
    queryFn:()=>localDelivery.available(method,city,state,pin,selectedPayment!),
    enabled:Boolean(user&&cart.length&&selectedPayment&&city.trim()&&state.trim()&&/^[1-9]\d{5}$/.test(pin)),
    retry:false,
  })
  const storageKey = user ? `factory1800:cod-checkout:v1:${user.id}` : null
  const [recoveryKey,setRecoveryKey] = useState(()=>readAttempt(storageKey)?.id)
  const attempt = useRef<CheckoutAttempt | null>(null)
  const submitting = useRef(false)
  const recovery = useQuery({
    queryKey: ['checkout-recovery',user?.id,recoveryKey],
    queryFn: () => orderService.recoverAttempt(user!.id,recoveryKey!),
    enabled: Boolean(recoveryKey && user && !confirmed),
    retry: false,
  })
  const create=useMutation({
    mutationFn:async(values:{shipping:ShippingAddress;billing:ShippingAddress})=>{
      if (!user || !selectedPayment || !displayedQuote?.checkout_terms||windowUnavailable||chosenWindow&&selectedPayment!=='cashfree') throw new Error('Refresh checkout to get the latest quote.')
      const {city,state,postal_code}=values.shipping
      if(!await localDelivery.available(method,city,state,postal_code,selectedPayment))
        throw new Error('Delivery is unavailable for this city, state and PIN.')
      const input = {shippingAddress:values.shipping,billingAddress:values.billing,couponCode,
        deliveryMethod:method,bundleId,shippingAddressId:selected==='new'?null:selected,checkoutTerms:displayedQuote.checkout_terms}
      const key = JSON.stringify({input,user:user.id,...(selectedPayment==='cashfree'?{payment:selectedPayment}:{})})
      const previous = attempt.current ?? readAttempt(storageKey)
      attempt.current = previous?.key === key ? previous : {key,id:newRequestId()}
      setRecoveryKey(undefined)
      writeAttempt(storageKey,attempt.current)
      if(selectedPayment==='cashfree')return cashfree.start({
        shipping_address:input.shippingAddress,billing_address:input.billingAddress,coupon_code:input.couponCode??null,
        delivery_method:input.deliveryMethod,shipping_address_id:input.shippingAddressId,checkout_terms:input.checkoutTerms??null,
      },attempt.current.id).then(result=>({id:result.id,online:true}))
      return orderService.create({...input,idempotencyKey:attempt.current.id}).then(id=>({id,online:false}))
    },
    onSuccess:({id,online:paidOnline})=>{
      if(paidOnline){
        writeAttempt(storageKey,null)
        clearCart()
        navigate(`/payment/return?id=${encodeURIComponent(id)}`,{replace:true})
        return
      }
      setConfirmed({id,reference:''})
      writeAttempt(storageKey,null)
      clearCart()
      void orderService.getMine(id).then(order=>setConfirmed({id,reference:order.order_number})).catch(()=>{})
    },
    onError:error=>{
      if (error instanceof CheckoutConflict) {
        attempt.current=null
        writeAttempt(storageKey,null)
        void quote.refetch()
        if(chosenWindow)void deliveryOffer.refetch()
        void addresses.refetch()
      }
    },
    onSettled:()=>{submitting.current=false},
  })
  const lines=(displayedQuote?.items??[]).map(line=>({...line,image:products.data?.find(product=>product.id===line.product_id)?.image}))
  const addressFrom=(data:FormData,prefix=''):ShippingAddress=>({recipient_name:String(data.get(`${prefix}name`)??''),phone:String(data.get(`${prefix}phone`)??''),line1:String(data.get(`${prefix}address`)??''),line2:String(data.get(`${prefix}address2`)??''),city:String(data.get(`${prefix}city`)??''),state:String(data.get(`${prefix}state`)??''),postal_code:String(data.get(`${prefix}pincode`)??''),country_code:'IN'})
  const submit=(event:React.FormEvent<HTMLFormElement>)=>{event.preventDefault();if(submitting.current||!displayedQuote?.checkout_terms||checkoutBusy||windowUnavailable)return;const data=new FormData(event.currentTarget);let shipping:ShippingAddress;if(selected!=='new'){const saved=addresses.data?.find((address)=>address.id===selected);if(!saved)return;shipping={recipient_name:saved.recipient_name,phone:saved.phone??'',line1:saved.line1,line2:saved.line2??'',city:saved.city,state:saved.state,postal_code:saved.postal_code,country_code:'IN'}}else shipping=addressFrom(data);const billing=billingSame?shipping:addressFrom(data,'billing_'),next:Record<string,string>={};for(const[key,value]of Object.entries(shipping))if(['recipient_name','line1','city','state','postal_code'].includes(key)&&!String(value).trim())next[key]='This field is required.';if(!/^\d{6}$/.test(shipping.postal_code))next.postal_code='Enter a 6-digit PIN code.';if(selectedPayment==='cashfree'&&!/^(?:91)?[6-9][0-9]{9}$/.test((shipping.phone??'').replace(/\D/g,'')))next.phone='Enter a valid Indian mobile number for online payment.'
  setErrors(next);if(!Object.keys(next).length){submitting.current=true;create.mutate({shipping,billing})}}
  if(recovery.data?.payment_method==='cashfree')return <Navigate to={`/payment/return?id=${encodeURIComponent(recovery.data.id)}`} replace/>
  const completed = confirmed ?? (recovery.data && {id:recovery.data.id,reference:recovery.data.order_number})
  if(completed)return <div className="page-shell checkout-complete"><Check/><span>Order confirmed</span><h1>Thank you for your order.</h1><p>{completed.reference && <>Your order reference is {completed.reference}. </>}Payment will be collected on delivery.</p><OrderSeller orderId={completed.id} identity={identity}/><a className="button button--primary" href="/account">View my orders</a></div>
  if(products.isError||quote.isError)return <div className="page-shell empty-state"><h1>We couldn’t prepare checkout.</h1><p>{quote.error?.message}</p><button className="button button--outline" onClick={()=>{void products.refetch();void quote.refetch()}}>Retry</button></div>
  if(recovery.isFetching)return <div className="page-shell empty-state" role="status">Checking your previous order…</div>
  if(!cart.length)return <div className="page-shell empty-state"><h1>Your bag is empty.</h1>{recoveryKey&&<button type="button" className="button button--outline" onClick={()=>void recovery.refetch()}>Check previous order</button>}<a className="button button--primary" href="/products">Continue shopping</a></div>
  return <div className="page-shell checkout-page"><header><span>Secure checkout</span><h1>Checkout</h1><p>Stock, discounts, tax and delivery are recalculated by the server before confirmation.</p></header><form onSubmit={submit} onChange={event=>{
    if(event.target instanceof HTMLInputElement&&['city','state','pincode'].includes(event.target.name)){
      const name=event.target.name==='pincode'?'postal_code':event.target.name
      const value=event.target.value.trim()
      setWindow(null)
      setEnteredDestination(previous=>({...previous,[name]:value}))
    }
  }} noValidate><div className="checkout-form"><fieldset><legend>Contact</legend><p>{user?.email}</p></fieldset>{addresses.data?.length?<fieldset><legend>Saved shipping addresses</legend><select value={selected} onChange={(event)=>{setSelected(event.target.value);setWindow(null)}}><option value="new">Use a new address</option>{addresses.data.map((address)=><option key={address.id} value={address.id}>{address.label} · {address.line1}, {address.city}</option>)}</select></fieldset>:null}{(!addresses.data?.length||selected==='new')&&<AddressFields errors={errors}/>}<fieldset><legend>Billing address</legend><label className="checkbox"><input type="checkbox" checked={billingSame} onChange={(event)=>setBillingSame(event.target.checked)}/> Same as shipping</label>{!billingSame&&<AddressFields prefix="billing_"/>}</fieldset><fieldset><legend>Delivery</legend>{methods.data?.map((item)=><label className="checkbox" key={item.id}><input type="radio" name="delivery" checked={method===item.code&&!chosenWindow} onChange={()=>{setMethod(item.code);setWindow(null)}}/><span><strong>{item.name}</strong> · {item.estimated_days_min}–{item.estimated_days_max} days · {item.code===method&&!chosenWindow&&quote.data&&!quote.isFetching?(quote.data.shipping_paise?formatPrice(quote.data.shipping_paise/100):'Complimentary'):'Rate shown when selected'}</span></label>)}{offered&&advertised&&<label className="checkbox">
    <input type="radio" name="delivery" checked={Boolean(accepted)} onChange={()=>{setWindow(offered);setPayment('cashfree')}}/>
    <span><strong>{isTodayDelivery(offered)?'Same-day delivery':'Next available delivery window'}</strong> · {formatDeliveryWindow(offered)} · {advertised.shipping_paise?formatPrice(advertised.shipping_paise/100):'Complimentary'} · Online payment</span>
  </label>}{windowUnavailable&&<p role="status">The selected window is unavailable. Choose another delivery option.</p>}{coverage.isFetching&&<p role="status">Checking local delivery…</p>}{coverage.data===false&&<p role="status">Delivery is unavailable for this city, state and PIN.</p>}{coverage.isError&&<p role="status">Delivery availability will be checked again before placing the order.</p>}</fieldset><fieldset><legend>Payment</legend>{cod.data===true&&!chosenWindow&&<label className="checkbox"><input type="radio" name="payment" checked={selectedPayment==='cod'} onChange={()=>setPayment('cod')}/> Cash on Delivery</label>}{online&&<label className="checkbox"><input type="radio" name="payment" checked={selectedPayment==='cashfree'} onChange={()=>setPayment('cashfree')}/> Pay online with Cashfree (sandbox)</label>}{selectedPayment==='cod'&&<p className="form-note">Pay when your order is delivered.</p>}{!selectedPayment&&<p className="form-note">Payment is currently unavailable.</p>}{errors.phone&&selected!=='new'&&<p role="alert">{errors.phone}</p>}</fieldset></div><aside className="order-summary checkout-summary"><h2>Your edit</h2><DirectSeller identity={identity}/>{lines.map((line)=><div className="checkout-line" key={line.variant_id}>{line.image&&<img src={line.image} alt=""/>}<span>{line.name}<small>Qty {line.quantity}</small></span><strong>{formatPrice(line.unit_price_paise*line.quantity/100)}</strong></div>)}<dl><Money label="Subtotal" value={displayedQuote?.subtotal_paise}/>{Boolean(displayedQuote?.discount_paise)&&<Money label="Discount" value={-displayedQuote!.discount_paise}/>}<Money label="Shipping" value={displayedQuote?.shipping_paise}/>{Boolean(displayedQuote?.tax_paise)&&<Money label="Tax" value={displayedQuote!.tax_paise}/>}<Money label="Total" value={displayedQuote?.total_paise}/></dl><button className="button button--primary" disabled={!selectedPayment||coverage.isFetching||coverage.data===false||create.isPending||checkoutBusy||windowUnavailable||!displayedQuote?.checkout_terms||Boolean(displayedQuote?.invalid_items)}>{create.isPending?'Confirming…':selectedPayment==='cashfree'?'Continue to payment':'Place COD order'}</button><small role="alert">{create.error?.message}</small></aside></form></div>
}
type CheckoutAttempt = {key:string;id:string}
function readAttempt(storageKey:string|null):CheckoutAttempt|null {
  try {
    const raw=storageKey && sessionStorage.getItem(storageKey)
    return raw ? JSON.parse(raw) as CheckoutAttempt : null
  } catch { return null }
}
function writeAttempt(storageKey:string|null, attempt:CheckoutAttempt|null) {
  if (!storageKey) return
  try {
    if (attempt) sessionStorage.setItem(storageKey,JSON.stringify(attempt))
    else sessionStorage.removeItem(storageKey)
  } catch { /* The mounted checkout still retains the in-memory attempt. */ }
}

function AddressFields({prefix='',errors={}}:{prefix?:string;errors?:Record<string,string>}){return <fieldset><legend>{prefix?'Billing address':'Shipping address'}</legend><div className="field-row"><Field name={`${prefix}name`} label="Full name" error={errors.recipient_name}/><Field name={`${prefix}phone`} label="Phone"/></div><Field name={`${prefix}address`} label="Address" error={errors.line1}/><Field name={`${prefix}address2`} label="Apartment, suite (optional)"/><div className="field-row"><Field name={`${prefix}city`} label="City" error={errors.city}/><Field name={`${prefix}pincode`} label="PIN code" error={errors.postal_code}/></div><Field name={`${prefix}state`} label="State" error={errors.state}/></fieldset>}
function Field({name,label,error}:{name:string;label:string;error?:string}){return <label className="field">{label}<input name={name} aria-invalid={Boolean(error)}/>{error&&<small>{error}</small>}</label>}
function Money({label,value}:{label:string;value?:number}){return <div><dt>{label}</dt><dd>{value===undefined?'—':formatPrice(value/100)}</dd></div>}

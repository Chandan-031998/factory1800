import {useEffect,useRef,useState} from 'react'
import {useQuery} from '@tanstack/react-query'
import {requireSupabase} from '../../lib/supabase'

type Parcel={id:string;reference:string|null;next_issue_at:string|null}
type IssuedCode={code:string;expires_at:string;next_issue_at:string}
const indiaTime=new Intl.DateTimeFormat('en-IN',{hour:'numeric',minute:'2-digit',timeZone:'Asia/Kolkata'})

export function DeliveryCodes({order,customer}:{order:string;customer:string}) {
  const parcels=useQuery({queryKey:['delivery-code-parcels',customer,order],retry:false,refetchInterval:15_000,
    queryFn:async()=>{
      const {data,error}=await requireSupabase().rpc('core_hd4_customer_parcels',{target:order})
      if(error)throw new Error('Delivery codes could not be checked.')
      return data as unknown as Parcel[]
    }})
  if(parcels.error)return <p className="account-error" role="alert">Delivery codes could not be checked.{' '}
    <button type="button" className="button button--outline" onClick={()=>void parcels.refetch()}>Retry</button></p>
  if(!parcels.data?.length)return null
  return <section className="demo-panel">
    <h2>Delivery codes</h2>
    <p>Give each code to your rider when you receive the matching parcel.</p>
    <div className="account-list">{parcels.data.map(parcel=><ParcelCode key={parcel.id} order={order} parcel={parcel}/>)}</div>
  </section>
}

function ParcelCode({order,parcel}:{order:string;parcel:Parcel}) {
  const [issued,setIssued]=useState<IssuedCode>()
  const [now,setNow]=useState(Date.now)
  const [busy,setBusy]=useState(false)
  const [error,setError]=useState('')
  const pending=useRef(false)
  const cooldown=Math.max(Date.parse(issued?.next_issue_at??'')||0,Date.parse(parcel.next_issue_at??'')||0)
  const expires=issued?Date.parse(issued.expires_at):0
  const superseded=Boolean(issued&&Date.parse(parcel.next_issue_at??'')>Date.parse(issued.next_issue_at))
  const code=issued&&expires>now&&!superseded?issued.code:undefined
  const wait=Math.max(0,Math.ceil((cooldown-now)/1000))
  useEffect(()=>{
    if(cooldown<=Date.now()&&expires<=Date.now())return
    const timer=window.setInterval(()=>{
      const time=Date.now()
      setNow(time)
      if(time>=Math.max(cooldown,expires))window.clearInterval(timer)
    },1000)
    return()=>window.clearInterval(timer)
  },[cooldown,expires])
  async function issue() {
    if(pending.current||cooldown>Date.now())return
    pending.current=true
    setBusy(true);setError('')
    try{
      const {data,error}=await requireSupabase().rpc('core_hd4_issue',{target:order,parcel:parcel.id})
      if(error){
        setError(error.code==='PT429'?'Delivery code limit reached. Wait before trying again.':'This parcel’s delivery code is unavailable. Refresh the order details.')
        return
      }
      setIssued(data as unknown as IssuedCode)
      setNow(Date.now())
    }catch{
      setError('The request could not be completed. Wait a minute before retrying in case a code was issued.')
    }finally{pending.current=false;setBusy(false)}
  }
  return <article>
    <h3>{parcel.reference??'Parcel'}</h3>
    {code&&<p role="status">Delivery code <strong className="delivery-code-value">{code}</strong>{' '}
      · Expires at {indiaTime.format(new Date(expires))} IST</p>}
    {issued&&!code&&<p>{superseded?'A newer code was issued.':'This code expired.'}</p>}
    {error&&<p role="alert" className="account-error">{error}</p>}
    <button type="button" className="button button--outline" disabled={busy||wait>0} onClick={()=>void issue()}>
      {busy?'Requesting…':cooldown?'Generate a new code':'Show delivery code'}
    </button>
    {wait>0&&<p>Request a new code in {wait}s.</p>}
  </article>
}

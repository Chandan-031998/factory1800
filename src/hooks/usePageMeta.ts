import { useEffect } from 'react'
import { useLocation } from 'react-router-dom'

type StructuredData=Record<string,unknown>|Array<Record<string,unknown>>
type PageMetaOptions={noindex?:boolean;structuredData?:StructuredData}

const privatePrefixes=['/admin','/account','/cart','/checkout','/track-order','/login','/register','/forgot-password','/reset-password','/auth']

function upsertMeta(selector:string,attributes:Record<string,string>){
  let element=document.head.querySelector<HTMLMetaElement>(selector)
  if(!element){element=document.createElement('meta');document.head.append(element)}
  Object.entries(attributes).forEach(([key,value])=>element!.setAttribute(key,value))
}

export function usePageMeta(title:string,description:string,options:PageMetaOptions={}){
  const {pathname}=useLocation(),structuredJson=JSON.stringify(options.structuredData??null)
  useEffect(()=>{
    const structuredData=JSON.parse(structuredJson) as StructuredData|null
    const configuredBase=String(import.meta.env.VITE_SITE_URL??'').replace(/\/$/,'')
    const base=configuredBase||window.location.origin
    const canonical=new URL(pathname,`${base}/`).toString()
    const noindex=options.noindex??privatePrefixes.some((prefix)=>pathname===prefix||pathname.startsWith(`${prefix}/`))
    document.title=`${title} | factory1800`
    upsertMeta('meta[name="description"]',{name:'description',content:description})
    upsertMeta('meta[name="robots"]',{name:'robots',content:noindex?'noindex, nofollow':'index, follow'})
    upsertMeta('meta[property="og:title"]',{property:'og:title',content:`${title} | factory1800`})
    upsertMeta('meta[property="og:description"]',{property:'og:description',content:description})
    upsertMeta('meta[property="og:url"]',{property:'og:url',content:canonical})
    let link=document.head.querySelector<HTMLLinkElement>('link[rel="canonical"]')
    if(!link){link=document.createElement('link');link.rel='canonical';document.head.append(link)}
    link.href=canonical

    document.querySelectorAll('script[data-fact18-schema]').forEach((node)=>node.remove())
    const organization={
      '@context':'https://schema.org','@type':'Organization',name:'factory1800',url:base,
      logo:new URL('/images/factory1800-logo.png',`${base}/`).toString(),
    }
    ;[organization,...(Array.isArray(structuredData)?structuredData:structuredData?[structuredData]:[])].forEach((value)=>{
      const script=document.createElement('script');script.type='application/ld+json';script.dataset.fact18Schema='true';script.text=JSON.stringify(value);document.head.append(script)
    })
    window.scrollTo({top:0,behavior:'instant'})
  },[title,description,pathname,options.noindex,structuredJson])
}

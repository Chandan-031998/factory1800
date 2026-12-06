import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { useLocation } from 'react-router-dom'
import { usePageMeta } from '../hooks/usePageMeta'
import { contentService } from '../services/content'

type PageContent={title:string;intro:string;sections:Array<[string,string]>}

const developmentContent:Record<string,PageContent>={
  about:{title:'The factory1800 Perspective',intro:'More than a saree. A statement.',sections:[['Our point of view','factory1800 is imagined as a contemporary saree and ethnic-accessories brand where the drape leads and every supporting piece is chosen with intention.']]},
  contact:{title:'Contact Us',intro:'We would love to hear from you.',sections:[]},
  shipping:{title:'Shipping Policy',intro:'Placeholder policy — requires business and legal approval.',sections:[['Before launch','Publish approved delivery thresholds, timelines, serviceable PIN codes and charges before production launch.']]},
  returns:{title:'Returns & Exchanges',intro:'Placeholder policy — requires business and legal approval.',sections:[['Before launch','Publish approved eligibility windows, exclusions, reverse logistics and refund timelines.']]},
  privacy:{title:'Privacy Policy',intro:'Placeholder policy — requires legal approval.',sections:[['Before launch','Publish an accurate notice covering Supabase authentication, orders, addresses, local guest shopping state, processors, retention and customer rights.']]},
  terms:{title:'Terms & Conditions',intro:'Placeholder terms — requires legal approval.',sections:[['Before launch','Publish approved commercial, payment, liability and dispute terms.']]},
  'saree-care':{title:'Saree Care Guide',intro:'A gentle starting point for caring for your drape.',sections:[['Storage','Store clean sarees in breathable covers, away from direct sunlight and moisture. Follow the product care label.']]},
  'size-guide':{title:'Blouse Size Guide',intro:'Measurements require catalogue approval.',sections:[['Finding your size','Measure around the fullest part of the bust and compare it with the approved chart for the specific product.']]},
  cancellation:{title:'Cancellation Policy',intro:'Placeholder policy — requires business and legal approval.',sections:[['Before launch','Define the cancellation window, fulfilment cut-off, refund method and exclusions.']]},
}

function fromRecord(record:Record<string,unknown>):PageContent{
  const body=record.body as {text?:unknown;sections?:unknown}|null
  const sections=Array.isArray(body?.sections)?body.sections.flatMap((item)=>{
    if(!item||typeof item!=='object')return[]
    const value=item as Record<string,unknown>
    return typeof value.title==='string'&&typeof value.copy==='string'?[[value.title,value.copy] as [string,string]]:[]
  }):typeof body?.text==='string'&&body.text.trim()?[[String(record.title),body.text] as [string,string]]:[]
  return{title:String(record.title),intro:String(record.excerpt??''),sections}
}

export default function InfoPage(){
  const {pathname}=useLocation(),slug=pathname.slice(1)||'about'
  const pageQuery=useQuery({queryKey:['content-page',slug],queryFn:()=>contentService.page(slug),enabled:slug!=='faqs',staleTime:300_000})
  const faqQuery=useQuery({queryKey:['faqs'],queryFn:contentService.faqs,enabled:slug==='faqs',staleTime:300_000})
  const developmentFallback=import.meta.env.DEV?developmentContent[slug]:undefined
  const page=slug==='faqs'?{title:'Frequently Asked Questions',intro:'Answers to common questions.',sections:(faqQuery.data??[]).map((item)=>[String(item.question),String(item.answer)] as [string,string])}:pageQuery.data?fromRecord(pageQuery.data):developmentFallback
  usePageMeta(page?.title??'Information',page?.intro??'factory1800 customer information and policies.')
  const loading=slug==='faqs'?faqQuery.isLoading:pageQuery.isLoading,error=slug==='faqs'?faqQuery.isError:pageQuery.isError
  return <div className="info-page"><header><span>factory1800</span><h1>{page?.title??'Information'}</h1><p>{page?.intro??''}</p></header><div>{loading&&<p role="status">Loading information…</p>}{error&&<p role="alert">This information could not be loaded. Please try again.</p>}{!loading&&!error&&!page&&<section><h2>Content pending</h2><p>This page has not yet been published by an administrator.</p></section>}{page?.sections.map(([title,copy])=><section key={title}><h2>{title}</h2><p>{copy}</p></section>)}{slug==='contact'&&<ContactForm/>}</div></div>
}

function ContactForm(){
  const [status,setStatus]=useState(''),[busy,setBusy]=useState(false)
  const submit=async(event:React.FormEvent<HTMLFormElement>)=>{event.preventDefault();setBusy(true);setStatus('');const form=event.currentTarget,data=new FormData(form);try{await contentService.contact({name:String(data.get('name')),email:String(data.get('email')),subject:String(data.get('subject')??''),message:String(data.get('message'))});setStatus('Thank you. Your message has been received.');form.reset()}catch{setStatus('We could not send your message. Please try again.')}finally{setBusy(false)}}
  return <form onSubmit={submit}><label>Name<input name="name" autoComplete="name" required/></label><label>Email<input name="email" type="email" autoComplete="email" required/></label><label>Subject<input name="subject"/></label><label>Message<textarea name="message" required minLength={10} rows={5}/></label><button className="button button--primary" disabled={busy}>{busy?'Sending…':'Send message'}</button><small role="status">{status}</small></form>
}

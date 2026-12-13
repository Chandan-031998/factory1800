import { Breadcrumbs } from '../features/seo/Breadcrumbs'
import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { Link, useLocation } from 'react-router-dom'
import { usePageMeta } from '../hooks/usePageMeta'
import { contentService } from '../services/content'

import { requireSupabase } from '../lib/supabase'
import { CompanyName, CorporateDetails, ParentLink } from '../features/business/Identity'
import { useBusiness } from '../features/business/settings'
import { informationRoutes, policies, type InformationPath, type PageContent } from '../features/business/policies'
import { GrievanceForm } from '../features/business/GrievanceForm'

function fromRecord(record:Record<string,unknown>):PageContent{
  const body=record.body as {text?:unknown;sections?:unknown}|null
  const sections=Array.isArray(body?.sections)?body.sections.flatMap((item)=>{
    if(!item||typeof item!=='object')return[]
    const value=item as Record<string,unknown>
    return typeof value.title==='string'&&typeof value.copy==='string'?[[value.title,value.copy] as [string,string]]:[]
  }):typeof body?.text==='string'&&body.text.trim()?[[String(record.title),body.text] as [string,string]]:[]
  return{title:String(record.title),intro:String(record.excerpt??''),sections}
}

export default function InfoPage() {
  const { pathname } = useLocation()
  const path = pathname.replace(/^\/|\/$/g, '') as InformationPath
  const slug = informationRoutes[path]
  const { identity } = useBusiness()
  const draft = policies[path]
  const faq = slug === 'faqs'
  const returnWindow = useQuery({
    queryKey:['public-return-window'], enabled:slug === 'returns' || slug === 'exchange-policy',
    queryFn:async () => {
      const { data,error } = await requireSupabase().from('website_settings').select('value')
        .eq('key','return_window_days').eq('is_public',true).maybeSingle()
      if (error) throw error
      return typeof data?.value === 'number' && Number.isInteger(data.value) && data.value > 0 ? data.value : null
    }, retry:false,
  })
  const pageQuery = useQuery({
    queryKey: ['content-page', slug], queryFn: () => contentService.page(slug),
    enabled: !faq && slug !== 'about', staleTime: 300_000, retry: false,
  })
  const faqQuery = useQuery({ queryKey: ['faqs'], queryFn: contentService.faqs, enabled: faq, staleTime: 300_000 })
  const record = pageQuery.data
  const recordBody = record?.body as { legal_reviewed?: boolean; effective_date?: string } | undefined
  const approved = Boolean(record && recordBody?.legal_reviewed === true)
  const configured = record ? fromRecord(record) : undefined
  const isPlaceholder = configured && /placeholder|requires (business and )?legal approval/i.test(configured.intro)
  const stored = draft && !approved && (isPlaceholder || !configured?.sections.length) ? undefined : configured
  const localGuides: Partial<Record<string,[string,string]>> = {
    'saree-care':['Storage and care','Air-dry and store sarees in breathable covers. Follow the care label for the specific fabric and any embellishments.'],
    'size-guide':['Taking measurements','Measure around the fullest part of the bust with a flexible tape. Compare the result with the size information for your chosen blouse.'],
  }
  const guide = localGuides[path]
  const page = faq ? {
    title: 'Frequently Asked Questions', intro: 'Answers to common questions.',
    sections: (faqQuery.data ?? []).map((item) => [String(item.question), String(item.answer)] as [string, string]),
  } : stored ?? draft ?? {
    title: slug === 'about' ? 'About Us' : slug === 'contact' ? 'Contact Us' : slug === 'saree-care' ? 'Saree Care Guide' : 'Blouse Size Guide',
    intro: slug === 'about' ? identity.tagline : '',
    sections: guide ? [guide] : [],
  }
  const loading = faq ? faqQuery.isLoading : pageQuery.isLoading
  const error = faq ? faqQuery.isError : pageQuery.isError
  const legal = Boolean(draft) && path !== 'legal-information'
  const dates = approved ? [
    ['Effective', recordBody?.effective_date ?? record?.published_at],
    ['Last updated', record?.updated_at],
  ] : []
  const breadcrumbs = [{name:'Home',path:'/'},{name:page.title,path:pathname}]
  usePageMeta(page.title, page.intro || `${identity.brand_name} customer information and policies.`,
    { breadcrumbs, ready:!loading || slug === 'about', noindex: (legal && !approved && path !== 'grievance-redressal') || (faq && !page.sections.length) })
  return <div className="info-page">
    <header><Breadcrumbs items={breadcrumbs}/><span>{identity.brand_name}</span><h1>{page.title}</h1>{page.intro && <p>{page.intro}</p>}</header>
    <div>
      {loading && !draft && <p role="status">Loading information…</p>}
      {error && !draft && <p role="alert">This information could not be loaded. Please try again.</p>}
      {legal && <p>{identity.brand_name} is a brand owned and operated by {identity.legal_name}, hereinafter referred to as the Company.</p>}
      {legal && !approved && path !== 'grievance-redressal' && <p>Draft policy under legal review.</p>}
      {dates.map(([label, value]) => typeof value === 'string' && !Number.isNaN(Date.parse(value)) &&
        <p key={String(label)}>{String(label)} <time dateTime={value}>{new Intl.DateTimeFormat('en-IN', { dateStyle: 'medium', timeZone: 'Asia/Kolkata' }).format(new Date(value))}</time></p>)}
      {slug === 'about' && <>
        <section><h2>Our Story</h2>
          <p>{identity.brand_name} is a fashion and lifestyle venture of {identity.legal_name}, bringing together the richness of Indian heritage and contemporary fashion.</p>
          <p>From timeless sarees and beautifully crafted blouses to jewellery and distinctive accessories, our collections celebrate individuality, craftsmanship and elegance.</p>
          <p>Through our Custom Studio, we offer a personalised shopping experience tailored to individual preferences, making every creation uniquely yours.</p>
        </section>
        <section><h2>Our Parent Company</h2>
          <p>{identity.brand_name} is a venture of {identity.parent_brand}, reflecting a shared appreciation for Indian heritage, thoughtful design and craftsmanship.</p>
          <a className="button button--outline" href={identity.parent_website} target="_blank" rel="noopener noreferrer">Discover {identity.parent_brand}</a>
        </section>
      </>}
      {page.sections.map(([title, copy]) => <section key={title}><h2>{title}</h2><p className="business-copy">{copy}</p></section>)}
      {returnWindow.data && !stored && <section><h2>Online requests</h2>
        <p>For an ordinary return or exchange request, use your account within {returnWindow.data} {returnWindow.data === 1 ? 'day' : 'days'} after delivery.</p>
        <p><Link to="/grievance-redressal">Contact the grievance officer</Link> to seek statutory remedies for a defective, damaged, incorrect or misrepresented product.</p>
      </section>}
      {['contact-us', 'legal-information', 'grievance-redressal'].includes(path) && <section>
        <h2>Company information</h2><p><CompanyName identity={identity} /></p>
        <CorporateDetails identity={identity} mode={path === 'grievance-redressal' ? 'grievance' : 'full'} />
      </section>}
      {path === 'legal-information' && <section><h2>Policies</h2><nav className="business-links" aria-label="Policies">
        {Object.entries(policies).filter(([key]) => key !== path).map(([key, value]) => <Link key={key} to={`/${key}`}>{value.title}</Link>)}
        <Link to="/contact-us">Contact Us</Link><ParentLink identity={identity}/>
      </nav></section>}
      {slug === 'contact' && <><ContactForm/><p><Link to="/grievance-redressal">Submit a formal complaint</Link></p></>}
      {path === 'grievance-redressal' && <GrievanceForm/>}
    </div>
  </div>
}

function ContactForm(){
  const [status,setStatus]=useState(''),[busy,setBusy]=useState(false)
  const submit=async(event:React.FormEvent<HTMLFormElement>)=>{event.preventDefault();setBusy(true);setStatus('');const form=event.currentTarget,data=new FormData(form);try{await contentService.contact({name:String(data.get('name')),email:String(data.get('email')),subject:String(data.get('subject')??''),message:String(data.get('message'))});setStatus('Thank you. Your message has been received.');form.reset()}catch{setStatus('We could not send your message. Please try again.')}finally{setBusy(false)}}
  return <form onSubmit={submit}><label>Name<input name="name" autoComplete="name" required/></label><label>Email<input name="email" type="email" autoComplete="email" required/></label><label>Subject<input name="subject"/></label><label>Message<textarea name="message" required minLength={10} rows={5}/></label><button className="button button--primary" disabled={busy}>{busy?'Sending…':'Send message'}</button><small role="status">{status}</small></form>
}

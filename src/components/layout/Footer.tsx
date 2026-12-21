import { ArrowRight } from 'lucide-react'
import { Link } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import { storefrontLink } from '../../lib/storefrontLink'
import { useState } from 'react'
import { BrandLogo } from '../BrandLogo'
import { CompanyName, CorporateDetails, ParentLink } from '../../features/business/Identity'
import { telephoneHref, whatsAppHref } from '../../features/business/support-contact'
import { useBusiness } from '../../features/business/settings'
import { socialProfiles } from '../../features/seo/metadata.mjs'
import { contentService } from '../../services/content'

const columns = [
  ['Shop', [['New Arrivals','/new-arrivals'],['Sarees','/sarees'],['Blouses','/blouses'],['Jewellery','/jewellery'],['Complete the Look','/complete-the-look'],['Custom Studio','/custom-studio']]],
  ['Assistance', [['Contact Us','/contact-us'],['FAQs','/faqs'],['Track Order','/track-order'],['Returns & Exchanges','/return-refund-policy'],['Grievance Redressal','/grievance-redressal']]],
  ['About', [['Our Story','/about-us'],['Shipping Policy','/shipping-policy'],['Privacy Policy','/privacy-policy'],['Terms & Conditions','/terms-and-conditions'],['Legal Information','/legal-information']]]
] as const

export function Footer() {
  const { identity } = useBusiness()
  const navigation=useQuery({queryKey:['navigation'],queryFn:contentService.navigation})
  const footerLinks=(navigation.data??[]).flatMap(item=>{
    const url=storefrontLink(item.url)
    return item.menu_key==='footer'&&!item.parent_id&&url?[{...item,url}]:[]
  })
  const socials = socialProfiles(identity)
  const whatsApp = whatsAppHref(identity.support_mobile)
  if (whatsApp) socials.push(['WhatsApp', whatsApp])
  const [email, setEmail] = useState('')
  const [message, setMessage] = useState('')
  const [busy,setBusy]=useState(false)
  const submit = async (event: React.FormEvent) => { event.preventDefault();if(!/^\S+@\S+\.\S+$/.test(email)){setMessage('Enter a valid email address.');return}setBusy(true);try{const result=await contentService.subscribe(email,'footer');setMessage(result.alreadyRegistered?'This email is already registered.':'Subscription request received.');setEmail('')}catch{setMessage('We could not save your subscription. Please try again.')}finally{setBusy(false)} }
  return <footer className="footer">
    <div className="footer-top shell">
      <div className="footer-brand">
        <Link to="/" className="footer-wordmark" aria-label="Factory1800 home"><BrandLogo alt="" /></Link>
        <p className="footer-tagline">{identity.tagline}</p>
        <p className="footer-attribution">A Venture of <ParentLink identity={identity} /></p>
        {socials.length > 0 && <nav className="footer-socials" aria-label="Social media">
          {socials.map(([name, url]) => <a key={name} href={url} target="_blank" rel="noopener noreferrer">
            <span className={`footer-social-icon footer-social-icon--${name.toLowerCase()}`} aria-hidden="true" />
            {name}
          </a>)}
        </nav>}
      </div>
      <nav className="footer-links" aria-label="Footer">
        {columns.map(([title, links]) => <div className="footer-column" key={title}>
          <h3>{title}</h3>
          <ul>{links.map(([label, path]) => <li key={path}><Link to={path}>{label}</Link></li>)}</ul>
        </div>)}
        {footerLinks.length>0&&<div className="footer-column"><h3>More from Factory1800</h3><ul>
          {footerLinks.map(item=><li key={item.id}>{item.url.startsWith('/')?<Link to={item.url}>{item.label}</Link>:<a href={item.url}>{item.label}</a>}</li>)}
        </ul></div>}
      </nav>
      <div className="footer-newsletter">
        <h3>Notes from Factory1800</h3>
        <p>New edits, styling ideas and stories of the drape.</p>
        <form onSubmit={submit}>
          <label className="sr-only" htmlFor="footer-email">Email address</label>
          <input id="footer-email" type="email" autoComplete="email" required value={email} onChange={(e) => setEmail(e.target.value)} placeholder="Email address" />
          <button type="submit" disabled={busy}>Subscribe <ArrowRight size={16} aria-hidden="true" /></button>
        </form>
        {message && <small role="status">{message}</small>}
      </div>
    </div>
    <section className="footer-corporate shell" aria-label="Corporate information">
      <div><h3>Owned and operated by</h3><p><CompanyName identity={identity} /></p></div>
      {identity.support_mobile && <div className="footer-support">
        <h3>Customer Support Mobile</h3>
        <a href={telephoneHref(identity.support_mobile)}>{identity.support_mobile}</a>
      </div>}
      <CorporateDetails identity={identity} showSupportMobile={false} />
    </section>
    <div className="footer-bottom shell"><span>© {new Date().getFullYear()} {identity.brand_name}. All Rights Reserved.</span><span>Developed by <a href="https://vertexsoftware.in" target="_blank" rel="noreferrer">vertexsoftware.in</a></span></div>
  </footer>
}

import { ArrowRight } from 'lucide-react'
import { Link } from 'react-router-dom'
import { useState } from 'react'
import { BrandLogo } from '../BrandLogo'
import { CompanyName, CorporateDetails, ParentLink } from '../../features/business/Identity'
import { useBusiness } from '../../features/business/settings'
import { contentService } from '../../services/content'

const columns = [
  ['Shop', [['New Arrivals','/new-arrivals'],['Sarees','/sarees'],['Blouses','/blouses'],['Jewellery','/jewellery'],['Complete the Look','/complete-the-look'],['Custom Studio','/custom-studio']]],
  ['Assistance', [['Contact Us','/contact-us'],['FAQs','/faqs'],['Track Order','/track-order'],['Returns & Exchanges','/return-refund-policy'],['Grievance Redressal','/grievance-redressal']]],
  ['About', [['Our Story','/about-us'],['Shipping Policy','/shipping-policy'],['Privacy Policy','/privacy-policy'],['Terms & Conditions','/terms-and-conditions'],['Legal Information','/legal-information']]]
] as const

export function Footer() {
  const { identity } = useBusiness()
  const socials = [['Instagram', identity.instagram], ['Facebook', identity.facebook],
    ['Pinterest', identity.pinterest], ['YouTube', identity.youtube]].filter(([, url]) => url)
  const [email, setEmail] = useState('')
  const [message, setMessage] = useState('')
  const [busy,setBusy]=useState(false)
  const submit = async (event: React.FormEvent) => { event.preventDefault();if(!/^\S+@\S+\.\S+$/.test(email)){setMessage('Enter a valid email address.');return}setBusy(true);try{const result=await contentService.subscribe(email,'footer');setMessage(result.alreadyRegistered?'This email is already registered.':'Please check your inbox to confirm your subscription.');setEmail('')}catch{setMessage('We could not save your subscription. Please try again.')}finally{setBusy(false)} }
  return <footer className="footer">
    <div className="footer-top shell">
      <div className="footer-brand"><Link to="/" className="wordmark" aria-label="Factory1800 home"><BrandLogo alt="" /></Link><p>{identity.tagline}</p><p className="footer-attribution">A Venture of <ParentLink identity={identity} /></p>
        {socials.length > 0 && <nav className="business-links" aria-label="Social media">
          {socials.map(([name, url]) => <a key={name} href={url} target="_blank" rel="noopener noreferrer">{name}</a>)}
        </nav>}
      </div>
      {columns.map(([title, links]) => <div className="footer-column" key={title}><h3>{title}</h3>{links.map(([label, path]) => <Link to={path} key={path}>{label}</Link>)}</div>)}
      <div className="footer-newsletter"><h3>Notes from Factory1800</h3><p>New edits, styling ideas and stories of the drape.</p><form onSubmit={submit}><label className="sr-only" htmlFor="footer-email">Email address</label><input id="footer-email" type="email" autoComplete="email" required value={email} onChange={(e) => setEmail(e.target.value)} placeholder="Email address" /><button aria-label="Subscribe" disabled={busy}><ArrowRight /></button></form>{message && <small role="status">{message}</small>}</div>
    </div>
    <section className="footer-corporate shell" aria-label="Corporate information">
      <div><h3>Owned and operated by</h3><p><CompanyName identity={identity} /></p></div>
      <CorporateDetails identity={identity} />
    </section>
    <div className="footer-bottom shell"><span>© {new Date().getFullYear()} {identity.brand_name}. All Rights Reserved.</span><span>Developed by <a href="https://vertexsoftware.in" target="_blank" rel="noreferrer">vertexsoftware.in</a></span></div>
  </footer>
}

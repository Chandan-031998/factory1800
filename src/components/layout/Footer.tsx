import { ArrowRight } from 'lucide-react'
import { Link } from 'react-router-dom'
import { useState } from 'react'
import { BrandLogo } from '../BrandLogo'
import { contentService } from '../../services/content'

const columns = [
  ['Shop', [['Sarees','/sarees'],['Blouses','/blouses'],['Jewellery','/jewellery'],['Complete the Look','/complete-the-look'],['Custom Studio','/custom-studio']]],
  ['Assistance', [['Contact Us','/contact'],['FAQs','/faqs'],['Track Order','/track-order'],['Returns & Exchanges','/returns']]],
  ['About', [['Our Story','/about'],['Shipping Policy','/shipping'],['Privacy Policy','/privacy'],['Terms & Conditions','/terms']]]
] as const

export function Footer() {
  const [email, setEmail] = useState('')
  const [message, setMessage] = useState('')
  const [busy,setBusy]=useState(false)
  const submit = async (event: React.FormEvent) => { event.preventDefault();if(!/^\S+@\S+\.\S+$/.test(email)){setMessage('Enter a valid email address.');return}setBusy(true);try{const result=await contentService.subscribe(email,'footer');setMessage(result.alreadyRegistered?'This email is already registered.':'Please check your inbox to confirm your subscription.');setEmail('')}catch{setMessage('We could not save your subscription. Please try again.')}finally{setBusy(false)} }
  return <footer className="footer">
    <div className="footer-top shell">
      <div className="footer-brand"><Link to="/" className="wordmark" aria-label="factory1800 home"><BrandLogo alt="" /></Link><p>Sarees and coordinated pieces for the way you live, celebrate and remember.</p></div>
      {columns.map(([title, links]) => <div className="footer-column" key={title}><h3>{title}</h3>{links.map(([label, path]) => <Link to={path} key={path}>{label}</Link>)}</div>)}
      <div className="footer-newsletter"><h3>Notes from factory1800</h3><p>New edits, styling ideas and stories of the drape.</p><form onSubmit={submit}><label className="sr-only" htmlFor="footer-email">Email address</label><input id="footer-email" type="email" autoComplete="email" required value={email} onChange={(e) => setEmail(e.target.value)} placeholder="Email address" /><button aria-label="Subscribe" disabled={busy}><ArrowRight /></button></form>{message && <small role="status">{message}</small>}</div>
    </div>
    <div className="footer-bottom shell"><span>© 2026 factory1800.</span><span>Policy and business content requires approval before launch.</span><span>Developed by <a href="https://vertexsoftware.in" target="_blank" rel="noreferrer">vertexsoftware.in</a></span></div>
  </footer>
}

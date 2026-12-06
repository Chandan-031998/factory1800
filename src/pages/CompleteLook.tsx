import { CompleteLookBuilder } from '../components/products/CompleteLookBuilder'
import { usePageMeta } from '../hooks/usePageMeta'

export default function CompleteLook() { usePageMeta('Complete the Look','Build a coordinated factory1800 saree outfit and add every selected piece together.'); return <div className="page-shell complete-look-page"><header className="simple-page-header"><span>Signature factory1800</span><h1>Complete the Look</h1><p>A saree sets the tone. You decide how the whole story comes together.</p></header><CompleteLookBuilder /></div> }

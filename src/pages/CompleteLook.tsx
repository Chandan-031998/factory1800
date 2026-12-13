import { Breadcrumbs } from '../features/seo/Breadcrumbs'
import { CompleteLookBuilder } from '../components/products/CompleteLookBuilder'
import { usePageMeta } from '../hooks/usePageMeta'

export default function CompleteLook() { const breadcrumbs=[{name:'Home',path:'/'},{name:'Complete the Look',path:'/complete-the-look'}]; usePageMeta('Complete the Look','Build a coordinated Factory1800 saree outfit and add every selected piece together.',{ category:true,breadcrumbs }); return <div className="page-shell complete-look-page"><header className="simple-page-header"><Breadcrumbs items={breadcrumbs}/><span>Signature Factory1800</span><h1>Complete the Look</h1><p>A saree sets the tone. You decide how the whole story comes together.</p></header><CompleteLookBuilder /></div> }

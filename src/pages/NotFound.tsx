import { Link } from 'react-router-dom'
import { usePageMeta } from '../hooks/usePageMeta'
export default function NotFound(){usePageMeta('Page Not Found','The requested factory1800 page could not be found.',{noindex:true});return <div className="not-found"><span>404</span><h1>This drape took a different turn.</h1><p>The page you are looking for is no longer here, or may never have been.</p><Link className="button button--primary" to="/">Return home</Link></div>}

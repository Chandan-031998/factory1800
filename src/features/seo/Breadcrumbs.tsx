import { Link } from 'react-router-dom'
import type { Crumb } from './metadata.mjs'

export function Breadcrumbs({ items }: { items: Crumb[] }) {
  return <nav className="store-breadcrumb" aria-label="Breadcrumb"><ol>
    {items.map(({name,path},index) => <li key={path}>{index === items.length-1
      ? <span aria-current="page">{name}</span> : <Link to={path}>{name}</Link>}</li>)}
  </ol></nav>
}

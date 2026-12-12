import { useId, useState } from 'react'
import { NavLink, useMatch } from 'react-router-dom'
import { Banknote, ChevronDown, ClipboardList, Factory, FileCheck, FileText, FolderTree, LayoutDashboard, Settings, SlidersHorizontal, Sparkles, Store } from 'lucide-react'
import { managementPath } from './api'

const links = [
  ['Overview', '', LayoutDashboard], ['Customisation Requests', 'requests', ClipboardList], ['Quotations', 'quotations', FileText],
  ['Design Approvals', 'designs', FileCheck], ['Production Orders', 'production', Factory], ['Categories', 'categories', FolderTree],
  ['Manufacturers', 'manufacturers', Store], ['Financial reports', 'finances', Banknote], ['Form Builder', 'forms', SlidersHorizontal], ['Settings', 'settings', Settings],
] as const

export function StudioNavigation({ collapsed, expand }: { collapsed: boolean; expand: () => void }) {
  const active = useMatch('/admin/custom-studio/*')
  const [expanded, setExpanded] = useState(Boolean(active))
  const id = useId()
  const open = expanded && !collapsed
  return <section className="admin-vendor-navigation">
    <h2><button type="button" aria-label="Custom Studio" title="Custom Studio" aria-expanded={open} aria-controls={id}
      className={active && collapsed ? 'active' : undefined}
      onClick={() => { if (collapsed) expand(); setExpanded(!open) }}>
      <Sparkles className="admin-vendor-section-icon" aria-hidden="true" />
      <span>Custom Studio</span><ChevronDown className="admin-vendor-chevron" aria-hidden="true" />
    </button></h2>
    <div id={id} className="admin-vendor-disclosure" inert={!open} aria-hidden={!open}>
      <div><ul>{links.map(([label, path, Icon]) => <li key={path}>
        <NavLink end={!path} to={path ? `${managementPath}/${path}` : managementPath}>
          <Icon aria-hidden="true" /><span>{label}</span>
        </NavLink>
      </li>)}</ul></div>
    </div>
  </section>
}

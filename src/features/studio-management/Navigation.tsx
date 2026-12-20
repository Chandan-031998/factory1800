import { NavLink, useMatch } from 'react-router-dom'
import { Banknote, ClipboardList, Factory, FileCheck, FileText, FolderTree, LayoutDashboard, Settings, SlidersHorizontal, Sparkles, Store } from 'lucide-react'
import { SidebarAccordion } from '../../components/admin/SidebarAccordion'
import { managementPath } from './api'

const links = [
  ['Overview', '', LayoutDashboard], ['Customisation Requests', 'requests', ClipboardList], ['Quotations', 'quotations', FileText],
  ['Design Approvals', 'designs', FileCheck], ['Production Orders', 'production', Factory], ['Categories', 'categories', FolderTree],
  ['Manufacturers', 'manufacturers', Store], ['Financial reports', 'finances', Banknote], ['Form Builder', 'forms', SlidersHorizontal], ['Settings', 'settings', Settings],
] as const

export function StudioNavigation({ collapsed, expand }: { collapsed: boolean; expand: () => void }) {
  const active = useMatch('/admin/custom-studio/*')
  return (
    <SidebarAccordion title="Custom Studio" icon={Sparkles} activePath={active?.pathname} collapsed={collapsed} expandSidebar={expand}>
      {links.map(([label, path, Icon]) => <li key={path}>
        <NavLink end={!path} to={path ? `${managementPath}/${path}` : managementPath}>
          <Icon aria-hidden="true" /><span>{label}</span>
        </NavLink>
      </li>)}
    </SidebarAccordion>
  )
}

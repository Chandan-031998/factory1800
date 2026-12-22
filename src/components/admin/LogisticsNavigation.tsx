import { NavLink, useMatch } from 'react-router-dom'
import { Truck } from 'lucide-react'
import { useAdmin } from '../../context/AdminContext'
import { canOpenAdminPath } from '../../lib/adminAccess'
import { logisticsRoot, logisticsSections } from '../../lib/logisticsRoutes'
import { SidebarAccordion } from './SidebarAccordion'

export function LogisticsNavigation({ collapsed, expandSidebar }:{collapsed:boolean;expandSidebar:()=>void}) {
  const route=useMatch('/admin/logistics/*')
  const access=useAdmin()
  const links=logisticsSections.filter(([,path])=>canOpenAdminPath(access,`${logisticsRoot}/${path}`))
  if(!links.length)return null
  return <SidebarAccordion title="Logistics & Shipments" icon={Truck} activePath={route?.pathname}
    collapsed={collapsed} expandSidebar={expandSidebar}>
    {links.map(([label,path])=><li key={path}><NavLink to={`${logisticsRoot}/${path}`}><span>{label}</span></NavLink></li>)}
  </SidebarAccordion>
}

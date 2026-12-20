import { NavLink, useMatch } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import {
  Boxes, ClipboardCheck, FileBarChart, FileCheck, FileText, FolderTree,
  Headset, IndianRupee, LayoutDashboard, MessagesSquare, Package, Settings,
  ShoppingBag, Store, TicketPercent, Truck, Undo2, Users, Wallet,
} from 'lucide-react'
import { useAuth } from '../../context/AuthContext'
import { hasAdminMfa } from '../../lib/adminMfa'
import { vendorQueueCountQuery } from '../../services/vendorAdmin'
import { SidebarAccordion } from './SidebarAccordion'

const modules = [
  ['Vendor Overview', LayoutDashboard, 'dashboard'],
  ['All Vendors', Users, ''],
  ['Pending Approvals', ClipboardCheck, 'approvals'],
  ['Document Verification', FileCheck, 'documents'],
  ['Vendor Products', Package, 'products'],
  ['Assigned Products', Package, 'assignments'],
  ['Category Requests', FolderTree, 'categories'],
  ['Vendor Inventory', Boxes, 'inventory'],
  ['Vendor Orders', ShoppingBag, 'orders'],
  ['Custom Requests', MessagesSquare, 'custom-requests'],
  ['Quotations', FileText, 'quotations'],
  ['Shipping & Logistics', Truck, 'shipping'],
  ['Returns & Disputes', Undo2, 'returns'],
  ['Commission Management', IndianRupee, 'commissions'],
  ['Payments & Settlements', Wallet, 'settlements'],
  ['Vendor Invoices', FileText, 'vendor-invoices'],
  ['Vendor Promotions', TicketPercent, 'promotions'],
  ['Vendor Reports', FileBarChart, 'reports'],
  ['Vendor Support', Headset, 'support'],
  ['Vendor Settings', Settings, 'settings'],
] as const

const vendorSections = new Set<string>(modules.flatMap(([, , route]) => route === undefined ? [] : [route]))

export function VendorNavigation({ sidebarCollapsed, expandSidebar }: {
  sidebarCollapsed: boolean
  expandSidebar: () => void
}) {
  const route = useMatch('/admin/vendors/*')
  const { session } = useAuth()
  const mfaVerified = hasAdminMfa(session)
  const count = useQuery({ ...vendorQueueCountQuery, enabled: mfaVerified })
  const pendingCount = mfaVerified ? count.data : undefined
  const vendorProfileRoute = route && !vendorSections.has(route.params['*']?.split('/')[0] ?? '')

  return (
    <SidebarAccordion
      title="Vendor Management"
      icon={Store}
      activePath={route?.pathname}
      collapsed={sidebarCollapsed}
      expandSidebar={expandSidebar}
      badge={pendingCount !== undefined && pendingCount > 0 && <b className="admin-vendor-count">{pendingCount}</b>}
    >
      {modules.map(([label, Icon, path]) => (
        <li key={label}>
          <NavLink
            to={path ? `/admin/vendors/${path}` : '/admin/vendors'}
            end={!path}
            className={({ isActive }) => isActive || (!path && vendorProfileRoute) ? 'active' : undefined}
          >
            <Icon aria-hidden="true" /><span>{label}</span>
            {path === 'approvals' && pendingCount !== undefined && <b className="admin-vendor-count" aria-label={`${pendingCount} awaiting review`}>{pendingCount}</b>}
          </NavLink>
        </li>
      ))}
    </SidebarAccordion>
  )
}

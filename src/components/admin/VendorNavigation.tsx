import { useId, useState } from 'react'
import { NavLink, useMatch } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import {
  Boxes, ChevronDown, ClipboardCheck, FileBarChart, FileCheck, FileText, FolderTree,
  Headset, IndianRupee, LayoutDashboard, MessagesSquare, Package, ReceiptText, Settings,
  ShoppingBag, Store, TicketPercent, Truck, Undo2, Users, Wallet,
} from 'lucide-react'
import { useAuth } from '../../context/AuthContext'
import { hasAdminMfa } from '../../lib/adminMfa'
import { vendorQueueCountQuery } from '../../services/vendorAdmin'

const modules = [
  ['Vendor Overview', LayoutDashboard, 'dashboard'],
  ['All Vendors', Users, ''],
  ['Pending Approvals', ClipboardCheck, 'approvals'],
  ['Document Verification', FileCheck, 'documents'],
  ['Vendor Products', Package, 'products'],
  ['Category Requests', FolderTree, 'categories'],
  ['Vendor Inventory', Boxes, 'inventory'],
  ['Vendor Orders', ShoppingBag, 'orders'],
  ['Custom Requests', MessagesSquare, 'custom-requests'],
  ['Quotations', FileText, 'quotations'],
  ['Purchase Orders', ReceiptText],
  ['Shipping & Logistics', Truck, 'shipping'],
  ['Returns & Disputes', Undo2, 'returns'],
  ['Commission Management', IndianRupee, 'commissions'],
  ['Payments & Settlements', Wallet, 'settlements'],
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
  const [expanded, setExpanded] = useState(Boolean(route))
  const id = useId()
  const { session } = useAuth()
  const mfaVerified = hasAdminMfa(session)
  const count = useQuery({ ...vendorQueueCountQuery, enabled: mfaVerified })
  const pendingCount = mfaVerified ? count.data : undefined
  const open = expanded && !sidebarCollapsed
  const vendorProfileRoute = route && !vendorSections.has(route.params['*']?.split('/')[0] ?? '')

  return (
    <section className="admin-vendor-navigation">
      <h2>
        <button
          type="button"
          aria-label="Vendor Management"
          aria-expanded={open}
          aria-controls={id}
          title="Vendor Management"
          className={route && sidebarCollapsed ? 'active' : undefined}
          onClick={() => {
            if (sidebarCollapsed) expandSidebar()
            setExpanded(!open)
          }}
        >
          <Store className="admin-vendor-section-icon" aria-hidden="true" />
          <span>Vendor Management</span>
          <ChevronDown className="admin-vendor-chevron" aria-hidden="true" />
          {sidebarCollapsed && pendingCount !== undefined && pendingCount > 0 && <b className="admin-vendor-count">{pendingCount}</b>}
        </button>
      </h2>
      <div className="admin-vendor-disclosure" id={id} inert={!open} aria-hidden={!open}>
        <div>
          <ul>
            {modules.map(([label, Icon, path]) => (
              path === undefined
                ? <li className="admin-vendor-unavailable" key={label} aria-disabled="true"><Icon aria-hidden="true" />{label}</li>
                : <li key={label}><NavLink
                    to={path ? `/admin/vendors/${path}` : '/admin/vendors'}
                    end={!path}
                    className={({ isActive }) => isActive || (!path && vendorProfileRoute) ? 'active' : undefined}
                  >
                    <Icon aria-hidden="true" /><span>{label}</span>
                    {path === 'approvals' && pendingCount !== undefined && <b className="admin-vendor-count" aria-label={`${pendingCount} awaiting review`}>{pendingCount}</b>}
                  </NavLink></li>
            ))}
          </ul>
        </div>
      </div>
    </section>
  )
}

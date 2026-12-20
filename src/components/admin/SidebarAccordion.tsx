import { useId, useState, type ReactNode } from 'react'
import { ChevronDown, type LucideIcon } from 'lucide-react'

export function SidebarAccordion({ title, icon: Icon, activePath, collapsed, expandSidebar, badge, children }: {
  title: string
  icon: LucideIcon
  activePath: string | undefined
  collapsed: boolean
  expandSidebar: () => void
  badge?: ReactNode
  children: ReactNode
}) {
  const id = useId()
  const [previousPath, setPreviousPath] = useState(activePath)
  const [expanded, setExpanded] = useState(Boolean(activePath))

  // Reopen for a new active page and retain the disclosure state when leaving the section.
  if (previousPath !== activePath) {
    setPreviousPath(activePath)
    if (activePath) setExpanded(true)
  }

  const open = expanded && !collapsed
  return (
    <section className="admin-nav-accordion" data-active={Boolean(activePath)}>
      <h2>
        <button
          type="button"
          aria-label={title}
          aria-expanded={open}
          aria-controls={id}
          title={title}
          onClick={() => {
            if (collapsed) expandSidebar()
            setExpanded(!open)
          }}
        >
          <span className="admin-nav-accordion__icon"><Icon aria-hidden="true" /></span>
          <span className="admin-nav-accordion__title">{title}</span>
          <ChevronDown className="admin-nav-accordion__chevron" aria-hidden="true" />
          {collapsed && badge}
        </button>
      </h2>
      <div className="admin-nav-accordion__panel" id={id} inert={!open} aria-hidden={!open}>
        <div><ul>{children}</ul></div>
      </div>
    </section>
  )
}

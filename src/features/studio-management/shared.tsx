import type { ReactNode } from 'react'
import { Link } from 'react-router-dom'
import { statusLabel } from './api'
import { requestPath, knownError } from './format'

export function Status({ value }: { value: string }) {
  return <span className="studio-management-status">{statusLabel(value)}</span>
}
export function AdminSection({ title, actions, children }: { title: string; actions?: ReactNode; children: ReactNode }) {
  return <section className="admin-panel studio-management-panel"><header><h2>{title}</h2>{actions}</header>{children}</section>
}
export function AdminHeader({ title, children }: { title: string; children?: ReactNode }) {
  return <header className="admin-page-header"><div><h1>{title}</h1></div><div className="admin-actions">{children}</div></header>
}
export function RequestLink({ id, children, section }: { id: string; children: ReactNode; section?: 'quotations'|'designs'|'production' }) {
  return <Link className="admin-vendor-table-link" to={requestPath(id)+(section?`?tab=${section}`:'')}>{children}</Link>
}
export function ErrorText({ error }: { error: unknown }) {
  return error ? <p className="admin-error studio-management-error" role="alert">{knownError(error)}</p> : null
}

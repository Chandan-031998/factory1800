import { useEffect, useRef, type ReactNode } from 'react'
import { ChevronLeft, ChevronRight, RefreshCw } from 'lucide-react'
import { supabaseConfiguration } from '../../../lib/supabase'
import { vendorStatusLabels, type VendorStatus } from '../../../services/vendorAdmin'

export function VendorLogo({ url, banner = false, fallback = null }: {
  url: string | null; banner?: boolean; fallback?: ReactNode
}) {
  if (!url || !supabaseConfiguration.url) return fallback
  if (!URL.canParse(url, supabaseConfiguration.url)) return fallback
  const image = new URL(url, supabaseConfiguration.url)
  if (image.origin !== new URL(supabaseConfiguration.url).origin || !image.pathname.startsWith('/storage/v1/object/public/')) return fallback
  return <img src={image.href} className={banner ? "admin-vendor-banner" : "admin-vendor-logo"} alt="" loading="lazy" referrerPolicy="no-referrer" />
}

export function VendorStatusBadge({ status }: { status: string }) {
  const text = vendorStatusLabels[status as VendorStatus] ?? status.replaceAll('_', ' ')
  return <span className={`admin-status admin-vendor-status ${status}`}>{text}</span>
}

export function VendorHeading({ title, detail, children }: { title: string; detail?: string; children?: ReactNode }) {
  return <header className="admin-page-header"><div><h1>{title}</h1>{detail && <p>{detail}</p>}</div>{children}</header>
}

export function VendorRefresh({ refresh, fetching }: { refresh: () => void; fetching: boolean }) {
  return <button className="admin-button" type="button" onClick={refresh} disabled={fetching}>
    <RefreshCw aria-hidden="true" /> Refresh
  </button>
}

export function VendorLoading() {
  return <div className="admin-panel" role="status" aria-label="Loading vendor data">
    {[0, 1, 2, 3].map(row => <div key={row} className="admin-skeleton" style={{ margin: '12px 0' }} />)}
  </div>
}

export function VendorEmpty({ children }: { children: ReactNode }) {
  return <div className="admin-empty"><div><p>{children}</p></div></div>
}

export function VendorPager({ page, total, change }: { page: number; total: number; change: (page: number) => void }) {
  const pages = Math.max(1, Math.ceil(total / 25))
  return <nav className="admin-vendor-pagination" aria-label="Vendor results pages">
    <span>{total.toLocaleString('en-IN')} records · Page {page} of {pages}</span>
    <button type="button" className="admin-button" disabled={page<=1} onClick={()=>change(page-1)}><ChevronLeft aria-hidden="true" /> Previous</button>
    <button type="button" className="admin-button" disabled={page>=pages} onClick={()=>change(page+1)}>Next <ChevronRight aria-hidden="true" /></button>
  </nav>
}

export function VendorTable({ columns, children }: { columns: string[]; children: ReactNode }) {
  return <div className="admin-table-wrap">
    <table className="admin-table">
      <thead><tr>{columns.map(column => <th scope="col" key={column}>{column}</th>)}</tr></thead>
      <tbody>{children}</tbody>
    </table>
  </div>
}

export function VendorDialog({ title, wide = false, fullScreen = false, close, children, busy = false }: {
  title: string; wide?: boolean; fullScreen?: boolean; close: () => void; children: ReactNode; busy?: boolean
}) {
  const ref = useRef<HTMLDialogElement>(null)
  useEffect(()=>{
    const dialog = ref.current
    dialog?.showModal()
    return ()=>dialog?.close()
  },[])
  return <dialog ref={ref} className={`admin-vendor-dialog${wide?' admin-vendor-dialog-wide':''}${fullScreen?' admin-dataset-fullscreen':''}`}
    aria-label={title} onCancel={event=>{event.preventDefault(); if (!busy) close()}}>
    <h2>{title}</h2>{children}
  </dialog>
}


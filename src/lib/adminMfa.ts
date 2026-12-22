import type { Session } from '@supabase/supabase-js'
import { matchPath } from 'react-router-dom'

export function requiresAdminMfa(pathname: string) {
  return import.meta.env.PROD || /^\/admin\/(dashboard|orders|returns|payments|reports|customers|products|categories|subcategories|catalog|collections|inventory|complete-look|coupons|banners|content|settings|shipping|logistics)(\/|$)/.test(pathname) || Boolean(matchPath('/admin/settings/business-legal', pathname) || matchPath('/admin/settings/seo', pathname) || matchPath('/admin/grievances', pathname) || matchPath('/admin/vendors/*', pathname) || matchPath('/admin/custom-studio/*', pathname))
}

// Route rendering follows the current session. Supabase verifies the JWT and
// enforces the admin role and AAL2 independently on the vendor RPCs.
export function hasAdminMfa(session: Session | null | undefined) {
  const payload = session?.access_token.split('.')[1]
  if (!payload) return false
  try {
    const base64 = payload.replaceAll('-', '+').replaceAll('_', '/')
    return JSON.parse(atob(base64)).aal === 'aal2'
  } catch {
    return false
  }
}

export function adminReturnPath(value: unknown) {
  const fallback = '/admin/dashboard'
  if (typeof value !== 'string' || !value.startsWith('/admin/')) return fallback
  const origin = 'https://admin.invalid'
  const url = new URL(value, origin)
  if (url.origin !== origin || !url.pathname.startsWith('/admin/') || matchPath('/admin/login', url.pathname)) return fallback
  return url.pathname + url.search + url.hash
}

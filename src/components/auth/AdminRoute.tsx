import { useQuery } from '@tanstack/react-query'
import { Navigate, Outlet, useLocation } from 'react-router-dom'
import { useAuth } from '../../context/AuthContext'
import { hasAdminMfa, requiresAdminMfa } from '../../lib/adminMfa'
import { adminLanding, canOpenAdminPath } from '../../lib/adminAccess'
import { adminService } from '../../services/admin'

export function AdminRoute() {
  const { user, session, loading } = useAuth()
  const { pathname, search, hash } = useLocation()
  const returnTo = pathname + search + hash
  const mfaRequired = requiresAdminMfa(pathname)
  const access = useQuery({
    queryKey: ['admin-access', user?.id],
    queryFn: () => adminService.verifyAccess(),
    enabled: Boolean(user),
    retry: false,
  })

  if (loading || access.isLoading) return <div className="page-loader" role="status"><span/><span/><span/><p>Verifying admin access…</p></div>
  if (!user) return <Navigate to="/admin/login" replace state={{ returnTo, mfaRequired }} />
  if (access.isError) return <Navigate to="/admin/login" replace state={{ returnTo, mfaRequired, accessError: access.error.message }} />
  if (!access.data?.allowed) return <Navigate to="/admin/login" replace state={{ accessError: 'This account does not have an assigned FACT18 admin role.' }} />
  if (!canOpenAdminPath(access.data,pathname)) return <Navigate to={adminLanding(access.data)} replace />
  if (mfaRequired && !hasAdminMfa(session)) return <Navigate to="/admin/login" replace state={{ returnTo, mfaRequired }} />
  return <Outlet />
}

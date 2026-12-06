import { useState } from 'react'
import { ArrowRight, LockKeyhole, ShieldCheck } from 'lucide-react'
import { useQuery } from '@tanstack/react-query'
import { Link, Navigate, useLocation, useNavigate } from 'react-router-dom'
import { authService } from '../services/auth'
import { adminService } from '../services/admin'
import { useAuth } from '../context/AuthContext'
import { BrandLogo } from '../components/BrandLogo'
import { usePageMeta } from '../hooks/usePageMeta'
import '../styles/admin.css'

export default function AdminLogin() {
  const { user } = useAuth()
  const navigate = useNavigate()
  const location = useLocation()
  const [error, setError] = useState(location.state?.mfaRequired ? 'Multi-factor authentication is required for production admin access.' : String(location.state?.accessError ?? ''))
  const [busy, setBusy] = useState(false)
  const sessionAccess = useQuery({
    queryKey: ['admin-login-access', user?.id],
    queryFn: () => adminService.verifyAccess(),
    enabled: Boolean(user) && !location.state?.mfaRequired,
    retry: false,
  })
  usePageMeta('Admin sign in', 'Secure role-verified access to factory1800 administration.', { noindex: true })

  if (user && !location.state?.mfaRequired && sessionAccess.isPending) return <div className="page-loader" role="status"><span /><span /><span /><p>Verifying admin access…</p></div>
  if (user && !location.state?.mfaRequired && sessionAccess.data?.allowed) return <Navigate to="/admin/dashboard" replace />

  const submit = async (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault()
    setBusy(true)
    setError('')
    const form = new FormData(event.currentTarget)
    const { error: signInError } = await authService.signIn(String(form.get('email')).trim(), String(form.get('password')))
    if (signInError) {
      setError(signInError.message)
      setBusy(false)
      return
    }
    try {
      const access = await adminService.verifyAccess()
      if (!access.allowed) {
        await authService.signOut()
        setError('This account does not have an assigned FACT18 admin role.')
        setBusy(false)
        return
      }
      navigate('/admin/dashboard', { replace: true })
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : 'Unable to verify admin access.')
      setBusy(false)
    }
  }

  const accessMessage = user && sessionAccess.data && !sessionAccess.data.allowed
    ? 'This signed-in account does not have an assigned FACT18 admin role.'
    : user && sessionAccess.isError
      ? `Unable to verify this account’s admin role: ${sessionAccess.error.message}`
      : error

  return <div className="admin-login">
    <aside className="admin-login__editorial">
      <img src="/images/auth.jpg" alt="" />
      <div className="admin-login__editorial-copy">
        <ShieldCheck aria-hidden="true" />
        <h2>Run the store<br />with confidence.</h2>
        <p>Catalogue, inventory and orders in one role-protected workspace.</p>
      </div>
    </aside>

    <main className="admin-login__main">
      <header>
        <Link to="/" aria-label="Return to the factory1800 storefront"><BrandLogo /></Link>
        <span>Administration</span>
      </header>

      <div className="admin-login__content">
        <div className="admin-login__heading">
          <h1>Welcome back.</h1>
          <p>Sign in with your assigned administrator account to continue.</p>
        </div>

        <form onSubmit={submit} noValidate>
          <label htmlFor="admin-email">Email address</label>
          <input id="admin-email" name="email" type="email" required autoComplete="username" inputMode="email" placeholder="name@factory1800.com" />

          <label htmlFor="admin-password">Password</label>
          <input id="admin-password" name="password" type="password" required autoComplete="current-password" placeholder="Enter your password" />

          {accessMessage && <div className="admin-login__error" role="alert">{accessMessage}</div>}

          <button type="submit" disabled={busy}>
            <span>{busy ? 'Verifying access…' : 'Sign in to admin'}</span>
            {!busy && <ArrowRight aria-hidden="true" />}
          </button>
        </form>

        <div className="admin-login__security">
          <LockKeyhole aria-hidden="true" />
          <p><strong>Role-protected access</strong><span>Permissions are verified against your database role after sign-in.</span></p>
        </div>
      </div>

      <footer><Link to="/">Return to storefront</Link><span>Authorised staff only</span></footer>
    </main>
  </div>
}

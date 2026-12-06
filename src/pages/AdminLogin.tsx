import { useEffect, useState } from 'react'
import { ArrowRight, KeyRound, LockKeyhole, LogOut, ShieldCheck } from 'lucide-react'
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
  const [error, setError] = useState(String(location.state?.accessError ?? ''))
  const [busy, setBusy] = useState(false)
  const [mfaReady, setMfaReady] = useState(Boolean(location.state?.mfaRequired))
  const [authenticatedAdmin, setAuthenticatedAdmin] = useState(false)
  const requiresMfa = import.meta.env.PROD || mfaReady
  const sessionAccess = useQuery({
    queryKey: ['admin-login-access', user?.id],
    queryFn: () => adminService.verifyAccess(),
    enabled: Boolean(user),
    retry: false,
  })
  const sessionMfa = useQuery({
    queryKey: ['admin-login-mfa', user?.id],
    queryFn: () => adminService.requireMfa(),
    enabled: Boolean(user) && Boolean(sessionAccess.data?.allowed) && requiresMfa,
    retry: false,
  })
  usePageMeta('Admin sign in', 'Secure role-verified access to factory1800 administration.', { noindex: true })

  if (user && (sessionAccess.isPending || (sessionAccess.data?.allowed && requiresMfa && sessionMfa.isLoading))) return <div className="page-loader" role="status"><span /><span /><span /><p>Verifying admin access…</p></div>
  if (user && sessionAccess.data?.allowed && (!requiresMfa || sessionMfa.data)) return <Navigate to="/admin/dashboard" replace />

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
      setAuthenticatedAdmin(true)
      if (import.meta.env.PROD) {
        const hasMfa = await adminService.requireMfa()
        if (!hasMfa) {
          setMfaReady(true)
          setBusy(false)
          return
        }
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
      : user && sessionMfa.isError
        ? `Unable to verify multi-factor authentication: ${sessionMfa.error.message}`
      : error

  const showMfa = Boolean(
    (requiresMfa && user && sessionAccess.data?.allowed && sessionMfa.data === false)
    || (mfaReady && authenticatedAdmin),
  )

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
        {showMfa ? <MfaVerification onVerified={() => navigate('/admin/dashboard', { replace: true })} /> : <>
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
        </>}

        <div className="admin-login__security">
          <LockKeyhole aria-hidden="true" />
          <p><strong>Role-protected access</strong><span>Permissions are verified against your database role after sign-in.</span></p>
        </div>
      </div>

      <footer><Link to="/">Return to storefront</Link><span>Authorised staff only</span></footer>
    </main>
  </div>
}

type TotpEnrollment = { id: string; qrCode: string; secret: string }

function MfaVerification({ onVerified }: { onVerified: () => void }) {
  const [factorId, setFactorId] = useState('')
  const [enrollment, setEnrollment] = useState<TotpEnrollment | null>(null)
  const [loading, setLoading] = useState(true)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')

  useEffect(() => {
    let active = true
    authService.listMfaFactors().then(({ data, error: factorsError }) => {
      if (!active) return
      if (factorsError) setError(factorsError.message)
      else setFactorId(data.totp[0]?.id ?? '')
      setLoading(false)
    })
    return () => { active = false }
  }, [])

  const beginEnrollment = async () => {
    setBusy(true)
    setError('')
    const factors = await authService.listMfaFactors()
    if (factors.error) {
      setError(factors.error.message)
      setBusy(false)
      return
    }
    for (const factor of factors.data.all.filter((item) => item.factor_type === 'totp' && item.status === 'unverified')) {
      const removal = await authService.unenrollMfaFactor(factor.id)
      if (removal.error) {
        setError(removal.error.message)
        setBusy(false)
        return
      }
    }
    const result = await authService.enrollTotp()
    if (result.error) setError(result.error.message)
    else {
      setFactorId(result.data.id)
      setEnrollment({ id: result.data.id, qrCode: result.data.totp.qr_code, secret: result.data.totp.secret })
    }
    setBusy(false)
  }

  const verify = async (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault()
    setBusy(true)
    setError('')
    const code = String(new FormData(event.currentTarget).get('code')).replace(/\s/g, '')
    const result = await authService.verifyTotp(factorId, code)
    if (result.error) {
      setError('That authentication code is invalid or expired. Enter the latest code from your app.')
      setBusy(false)
      return
    }
    onVerified()
  }

  const signOut = async () => {
    setBusy(true)
    await authService.signOut()
    window.location.assign('/admin/login')
  }

  if (loading) return <div className="admin-login__mfa-loading" role="status">Checking multi-factor authentication…</div>

  return <div className="admin-login__mfa">
    <div className="admin-login__heading">
      <KeyRound aria-hidden="true" />
      <h1>{factorId ? (enrollment ? 'Secure your account.' : 'Verify it’s you.') : 'Secure your account.'}</h1>
      <p>{factorId ? (enrollment ? 'Scan this QR code in an authenticator app, then enter its six-digit code.' : 'Enter the six-digit code from your authenticator app.') : 'Production administration requires an authenticator app before access can be granted.'}</p>
    </div>

    {!factorId && <button className="admin-login__setup" type="button" disabled={busy} onClick={() => void beginEnrollment()}>
      <span>{busy ? 'Preparing…' : 'Set up authenticator'}</span><ArrowRight aria-hidden="true" />
    </button>}

    {enrollment && <div className="admin-login__qr">
      <img src={enrollment.qrCode} alt="QR code for FACTORY1800 multi-factor authentication" />
      <p>Can’t scan it? Enter this setup key manually:</p>
      <code>{enrollment.secret}</code>
    </div>}

    {factorId && <form onSubmit={verify} noValidate>
      <label htmlFor="admin-mfa-code">Authentication code</label>
      <input id="admin-mfa-code" name="code" type="text" required autoFocus autoComplete="one-time-code" inputMode="numeric" pattern="[0-9]{6}" minLength={6} maxLength={6} placeholder="000000" />
      {error && <div className="admin-login__error" role="alert">{error}</div>}
      <button type="submit" disabled={busy}>
        <span>{busy ? 'Verifying code…' : enrollment ? 'Enable MFA and continue' : 'Verify and continue'}</span>
        {!busy && <ArrowRight aria-hidden="true" />}
      </button>
    </form>}

    {!factorId && error && <div className="admin-login__error" role="alert">{error}</div>}
    <button className="admin-login__signout" type="button" disabled={busy} onClick={() => void signOut()}><LogOut aria-hidden="true" /> Sign in with a different account</button>
  </div>
}

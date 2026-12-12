import { useEffect, useRef, useState } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { studioReturnPath } from '../features/custom-studio/returnPath'
import { authService } from '../services/auth'

async function completeAuthentication() {
  const params = new URLSearchParams(window.location.search)
  const code = params.get('code')
  if (code) {
    const result = await authService.exchangeCode(code)
    if (result.error) throw result.error
  } else {
    const session = await authService.getSession()
    if (session.error || !session.data.session) {
      throw session.error ?? new Error('This authentication link is no longer valid.')
    }
  }
  const roles = await authService.getRoles()
  return studioReturnPath(params.get('studio')) ?? (roles.includes('admin') ? '/admin/dashboard' : '/account')
}

export default function AuthCallback() {
  const navigate = useNavigate()
  const completion = useRef<Promise<string> | null>(null)
  const [error, setError] = useState('')

  useEffect(() => {
    let active = true
    completion.current ??= completeAuthentication()
    void completion.current.then((path) => {
      if (active) navigate(path, { replace: true })
    }, (reason: unknown) => {
      if (active) setError(reason instanceof Error ? reason.message : 'Unable to verify this authentication link.')
    })
    return () => { active = false }
  }, [navigate])

  return <div className="page-shell empty-state">{error ? <>
    <h1>We couldn’t verify that link.</h1><p>{error}</p>
    <Link className="button button--primary" to="/login">Return to sign in</Link>
  </> : <><h1>Confirming your account…</h1><p>Please keep this page open for a moment.</p></>}</div>
}

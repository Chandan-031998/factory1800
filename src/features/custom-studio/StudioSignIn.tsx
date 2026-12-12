import { useState, type FormEvent } from 'react'
import { Button } from '../../components/common/Button'
import { authService } from '../../services/auth'

export function StudioSignIn({ returnTo }: { returnTo: string }) {
  const [register, setRegister] = useState(false)
  const [busy, setBusy] = useState(false)
  const [message, setMessage] = useState('')
  const [error, setError] = useState('')

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    setBusy(true)
    setMessage('')
    setError('')
    const input = new FormData(event.currentTarget)
    try {
      const email = String(input.get('email') ?? '').trim()
      const password = String(input.get('password') ?? '')
      if (register) {
        const name = String(input.get('name') ?? '').trim()
        if (name.length < 2) throw new Error('Enter your full name.')
        const result = await authService.signUp(email, password, name, returnTo)
        if (result.error) throw result.error
        if (!result.data.session) setMessage('Verify your email to continue. Your category and saved selections can resume in this tab. Keep it open to retain measurements and files entered here.')
      } else {
        const { error } = await authService.signIn(email, password)
        if (error) throw error
      }
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : 'Unable to sign in. Please try again.')
    } finally {
      setBusy(false)
    }
  }

  return <section className="studio-auth" id="studio-sign-in" aria-labelledby="studio-sign-in-title">
    <h2 id="studio-sign-in-title">{register ? 'Create an account to continue' : 'Sign in to save or submit your request'}</h2>
    <form onSubmit={(event) => void submit(event)} className="studio-field-grid">
      {register && <label className="studio-field">Full name<input name="name" required autoComplete="name" /></label>}
      <label className="studio-field">Email address<input name="email" type="email" required autoComplete="email" /></label>
      <label className="studio-field">Password<input name="password" type="password" minLength={register ? 8 : undefined}
        autoComplete={register ? 'new-password' : 'current-password'} required /></label>
      <div className="studio-actions studio-wide">
        <Button type="submit" disabled={busy}>{register ? 'Create account' : 'Sign in'}</Button>
        <Button type="button" variant="text" disabled={busy} onClick={() => { setRegister(!register); setMessage(''); setError('') }}>
          {register ? 'Already have an account?' : 'Create an account'}
        </Button>
      </div>
      {message && <p role="status" className="studio-wide">{message}</p>}
      {error && <p role="alert" className="studio-wide">{error}</p>}
    </form>
  </section>
}

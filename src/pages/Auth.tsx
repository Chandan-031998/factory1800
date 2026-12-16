import { useState } from 'react'
import { Link, Navigate, useLocation, useNavigate } from 'react-router-dom'
import { ArrowRight } from 'lucide-react'
import { usePageMeta } from '../hooks/usePageMeta'
import { BrandLogo } from '../components/BrandLogo'
import { authService } from '../services/auth'
import { useAuth } from '../context/AuthContext'

type Mode='login'|'register'|'forgot'|'reset'
const content:Record<Mode,[string,string]>= {login:['Welcome back','Sign in to revisit your saved pieces and orders.'],register:['Create your account','Save your edit and move through checkout with ease.'],forgot:['Reset your password','We’ll send a secure recovery link to your email.'],reset:['Choose a new password','Use at least eight characters for your new password.']}

export default function Auth(){
  const {pathname,state}=useLocation();const navigate=useNavigate();const {user}=useAuth()
  const mode:Mode=pathname==='/register'?'register':pathname==='/forgot-password'?'forgot':pathname==='/reset-password'?'reset':'login'
  const [message,setMessage]=useState('');const [error,setError]=useState('');const [busy,setBusy]=useState(false)
  usePageMeta(content[mode][0],content[mode][1])
  if(user&&mode!=='reset')return <Navigate to={state?.from??'/account'} replace/>
  const submit=async(e:React.FormEvent<HTMLFormElement>)=>{e.preventDefault();setError('');setMessage('');setBusy(true);const data=new FormData(e.currentTarget);const email=String(data.get('email')??'').trim();const password=String(data.get('password')??'');const name=String(data.get('name')??'').trim();try{
    if(mode==='login'){const {error:authError}=await authService.signIn(email,password);if(authError)throw authError;navigate(state?.from??'/account',{replace:true})}
    if(mode==='register'){if(name.length<2)throw new Error('Enter your full name.');if(password.length<8)throw new Error('Password must be at least 8 characters.');const {data:result,error:authError}=await authService.signUp(email,password,name);if(authError)throw authError;setMessage(result.session?'Your account is ready.':'Check your email to verify your account before signing in.')}
    if(mode==='forgot'){const {error:authError}=await authService.resetPassword(email,`${window.location.origin}/reset-password`);if(authError)throw authError;setMessage('If an account exists for that email, a recovery link is on its way.')}
    if(mode==='reset'){if(password.length<8)throw new Error('Password must be at least 8 characters.');const {error:authError}=await authService.updatePassword(password);if(authError)throw authError;setMessage('Your password has been changed.');window.setTimeout(()=>navigate('/account',{replace:true}),800)}
  }catch(reason){setError(reason instanceof Error?reason.message:'Unable to complete that request. Please try again.')}finally{setBusy(false)}}
  async function continueWithGoogle() {
    setError('')
    setMessage('')
    setBusy(true)
    try {
      const { error: authError } = await authService.signInWithGoogle(state?.from)
      if (authError) throw authError
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : 'Unable to sign in with Google. Please try again.')
    } finally {
      setBusy(false)
    }
  }

  const [title, copy] = content[mode]
  return (
    <div className="auth-page">
      <div className="auth-image">
        <img src="/images/auth.webp" alt="factory1800 saree editorial" />
        <span>The art of arriving<br />as yourself.</span>
      </div>
      <div className="auth-form">
        <Link to="/" className="wordmark" aria-label="factory1800 home"><BrandLogo alt="" /></Link>
        <div>
          <h1>{title}</h1>
          <p>{copy}</p>
          <form onSubmit={submit} noValidate>
            {mode === 'register' && <label>Full name<input name="name" required autoComplete="name" /></label>}
            {mode !== 'reset' && <label>Email address<input name="email" type="email" required autoComplete="email" /></label>}
            {mode !== 'forgot' && (
              <label>
                {mode === 'reset' ? 'New password' : 'Password'}
                <input name="password" type="password" minLength={8} required autoComplete={mode === 'login' ? 'current-password' : 'new-password'} />
              </label>
            )}
            <button className="button button--primary" disabled={busy}>
              {busy ? 'Please wait…' : mode === 'login' ? 'Sign in' : mode === 'register' ? 'Create account' : mode === 'forgot' ? 'Send recovery link' : 'Update password'} <ArrowRight />
            </button>
          </form>
          <small role={error ? 'alert' : 'status'}>{error || message}</small>
          {mode === 'login' && (
            <>
              <button className="google-sign-in" type="button" disabled={busy} onClick={continueWithGoogle}>
                <img src="/images/google-g.png" alt="" width="20" height="20" />
                Continue with Google
              </button>
              <Link to="/forgot-password">Forgot password?</Link>
              <p>New to factory1800? <Link to="/register">Create an account</Link></p>
            </>
          )}
          {mode === 'register' && <p>Already have an account? <Link to="/login">Sign in</Link></p>}
          {mode === 'forgot' && <Link to="/login">Return to sign in</Link>}
        </div>
      </div>
    </div>
  )
}

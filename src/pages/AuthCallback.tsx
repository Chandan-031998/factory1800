import {useEffect,useState} from 'react'
import {Link,useNavigate} from 'react-router-dom'
import {authService} from '../services/auth'

export default function AuthCallback(){
  const navigate=useNavigate(),[error,setError]=useState('')
  useEffect(()=>{let active=true;const complete=async()=>{try{const params=new URLSearchParams(location.search),code=params.get('code');if(code){const result=await authService.exchangeCode(code);if(result.error)throw result.error}else{const session=await authService.getSession();if(session.error||!session.data.session)throw session.error??new Error('This authentication link is no longer valid.')}const roles=await authService.getRoles();if(active)navigate(roles.includes('admin')?'/admin/dashboard':'/account',{replace:true})}catch(reason){if(active)setError(reason instanceof Error?reason.message:'Unable to verify this authentication link.')}};void complete();return()=>{active=false}},[navigate])
  return <div className="page-shell empty-state">{error?<><h1>We couldn’t verify that link.</h1><p>{error}</p><Link className="button button--primary" to="/login">Return to sign in</Link></>:<><h1>Confirming your account…</h1><p>Please keep this page open for a moment.</p></>}</div>
}

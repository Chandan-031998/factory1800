import { requireSupabase } from '../lib/supabase'
import { studioReturnPath } from '../features/custom-studio/returnPath'

function callbackUrl(from?: string) {
  const redirect = new URL('/auth/callback', window.location.origin)
  const returnTo = studioReturnPath(from ?? null)
  if (returnTo) redirect.searchParams.set('studio', returnTo)
  return redirect.toString()
}

export const authService = {
  signUp(email: string, password: string, fullName: string, from?: string) {
    return requireSupabase().auth.signUp({ email, password, options: { data: { full_name: fullName }, emailRedirectTo: callbackUrl(from) } })
  },
  signIn(email: string, password: string) {
    return requireSupabase().auth.signInWithPassword({ email, password })
  },
  signInWithGoogle(from?: string) {
    return requireSupabase().auth.signInWithOAuth({
      provider: 'google',
      options: { redirectTo: callbackUrl(from) },
    })
  },
  signOut() {
    return requireSupabase().auth.signOut()
  },
  resetPassword(email: string, redirectTo?: string) {
    return requireSupabase().auth.resetPasswordForEmail(email, redirectTo ? { redirectTo } : undefined)
  },
  getSession() {
    return requireSupabase().auth.getSession()
  },
  updatePassword(password: string) {
    return requireSupabase().auth.updateUser({ password })
  },
  resendVerification(email: string) {
    return requireSupabase().auth.resend({ type: 'signup', email })
  },
  exchangeCode(code: string) {
    return requireSupabase().auth.exchangeCodeForSession(code)
  },
  async getRoles() {
    const { data, error } = await requireSupabase().rpc('get_my_roles')
    if (error) throw error
    return data
  },
  listMfaFactors() {
    return requireSupabase().auth.mfa.listFactors()
  },
  enrollTotp() {
    return requireSupabase().auth.mfa.enroll({
      factorType: 'totp',
      friendlyName: 'FACTORY1800 admin',
      issuer: 'FACTORY1800',
    })
  },
  unenrollMfaFactor(factorId: string) {
    return requireSupabase().auth.mfa.unenroll({ factorId })
  },
  verifyTotp(factorId: string, code: string) {
    return requireSupabase().auth.mfa.challengeAndVerify({ factorId, code })
  },
}

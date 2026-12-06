import { requireSupabase } from '../lib/supabase'

export const authService = {
  signUp(email: string, password: string, fullName: string) {
    return requireSupabase().auth.signUp({ email, password, options: { data: { full_name: fullName }, emailRedirectTo: `${window.location.origin}/auth/callback` } })
  },
  signIn(email: string, password: string) {
    return requireSupabase().auth.signInWithPassword({ email, password })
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
  getAssuranceLevel() {
    return requireSupabase().auth.mfa.getAuthenticatorAssuranceLevel()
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

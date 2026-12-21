// @vitest-environment jsdom
import '@testing-library/jest-dom/vitest'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { cleanup, render, screen } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import AdminLogin from './AdminLogin'

const mocks = vi.hoisted(() => ({
  session: null as {access_token:string} | null,
  user: null as { id: string; email: string } | null,
  verifyAccess: vi.fn(),
  listMfaFactors: vi.fn(),
  enrollTotp: vi.fn(),
  unenrollMfaFactor: vi.fn(),
  verifyTotp: vi.fn(),
  signIn: vi.fn(),
  signOut: vi.fn(),
}))

vi.mock('../context/AuthContext', () => ({ useAuth: () => ({ user: mocks.user, session: mocks.session }) }))
vi.mock('../services/admin', () => ({ adminService: { verifyAccess: mocks.verifyAccess } }))
vi.mock('../services/auth', () => ({ authService: {
  signIn: mocks.signIn,
  signOut: mocks.signOut,
  listMfaFactors: mocks.listMfaFactors,
  enrollTotp: mocks.enrollTotp,
  unenrollMfaFactor: mocks.unenrollMfaFactor,
  verifyTotp: mocks.verifyTotp,
} }))
vi.mock('../hooks/usePageMeta', () => ({ usePageMeta: vi.fn() }))

function renderLogin(initialEntry: string | { pathname: string; state: { mfaRequired: boolean } } = '/admin/login') {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(<QueryClientProvider client={client}><MemoryRouter initialEntries={[initialEntry]}><Routes><Route path="/admin/login" element={<AdminLogin />} /><Route path="/admin/dashboard" element={<h1>Admin dashboard</h1>} /></Routes></MemoryRouter></QueryClientProvider>)
}

describe('AdminLogin role-aware redirect', () => {
  afterEach(cleanup)
  beforeEach(() => {
    mocks.session = null
    mocks.user = { id: 'admin-user', email: 'admin@example.test' }
    for (const mock of Object.values(mocks)) if (typeof mock === 'function' && 'mockReset' in mock) mock.mockReset()
  })

  it('redirects a signed-in user only after the admin role is verified', async () => {
    mocks.verifyAccess.mockResolvedValue({ allowed: true, roles: ['admin'] })
    mocks.session = {access_token:`fixture.${btoa(JSON.stringify({aal:'aal2'}))}.fixture`}
    renderLogin()
    expect(await screen.findByRole('heading', { name: 'Admin dashboard' })).toBeInTheDocument()
    expect(mocks.verifyAccess).toHaveBeenCalled()
  })

  it('keeps a signed-in non-admin on the login page with a clear error', async () => {
    mocks.verifyAccess.mockResolvedValue({ allowed: false, roles: ['customer'] })
    renderLogin()
    expect(await screen.findByRole('alert')).toHaveTextContent('does not have an assigned FACT18 admin role')
    expect(screen.queryByRole('heading', { name: 'Admin dashboard' })).not.toBeInTheDocument()
  })

  it('asks for a TOTP code when MFA is required and a factor is enrolled', async () => {
    mocks.verifyAccess.mockResolvedValue({ allowed: true, roles: ['admin'] })
    mocks.listMfaFactors.mockResolvedValue({
      data: { all: [{ id: 'factor-1', factor_type: 'totp', status: 'verified' }], totp: [{ id: 'factor-1', factor_type: 'totp', status: 'verified' }] },
      error: null,
    })
    renderLogin({ pathname: '/admin/login', state: { mfaRequired: true } })
    await vi.waitFor(() => expect(mocks.verifyAccess).toHaveBeenCalled())
    expect(await screen.findByRole('heading', { name: 'Verify it’s you.' })).toBeInTheDocument()
    expect(screen.getByLabelText('Authentication code')).toHaveAttribute('autocomplete', 'one-time-code')
    expect(screen.getByRole('button', { name: /Verify and continue/ })).toBeInTheDocument()
  })
})

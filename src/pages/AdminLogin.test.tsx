// @vitest-environment jsdom
import '@testing-library/jest-dom/vitest'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { cleanup, render, screen } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import AdminLogin from './AdminLogin'

const mocks = vi.hoisted(() => ({
  user: null as { id: string; email: string } | null,
  verifyAccess: vi.fn(),
}))

vi.mock('../context/AuthContext', () => ({ useAuth: () => ({ user: mocks.user }) }))
vi.mock('../services/admin', () => ({ adminService: { verifyAccess: mocks.verifyAccess } }))
vi.mock('../services/auth', () => ({ authService: { signIn: vi.fn(), signOut: vi.fn() } }))
vi.mock('../hooks/usePageMeta', () => ({ usePageMeta: vi.fn() }))

function renderLogin() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(<QueryClientProvider client={client}><MemoryRouter initialEntries={['/admin/login']}><Routes><Route path="/admin/login" element={<AdminLogin />} /><Route path="/admin/dashboard" element={<h1>Admin dashboard</h1>} /></Routes></MemoryRouter></QueryClientProvider>)
}

describe('AdminLogin role-aware redirect', () => {
  afterEach(cleanup)
  beforeEach(() => { mocks.user = { id: 'admin-user', email: 'admin@example.test' }; mocks.verifyAccess.mockReset() })

  it('redirects a signed-in user only after the admin role is verified', async () => {
    mocks.verifyAccess.mockResolvedValue({ allowed: true, roles: ['admin'] })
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
})

import { authService } from './auth'
import { adminDataService } from './adminData'
import type { AdminAccess } from '../lib/adminAccess'

export const adminService = {
  async roles() { return authService.getRoles() },
  async verifyAccess(): Promise<AdminAccess> {
    const roles = await authService.getRoles()
    const permissions = roles.some(role => role !== 'customer') ? await adminDataService.permissions() : []
    return { roles, permissions, allowed: roles.includes('admin') || (roles.some(role=>role!=='customer') && permissions.length>0) }
  },
}

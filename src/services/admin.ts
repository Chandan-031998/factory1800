import { authService } from './auth'
export const adminService={async roles(){return authService.getRoles()},async verifyAccess(){const roles=await authService.getRoles();return{roles,allowed:roles.includes('admin')}}}

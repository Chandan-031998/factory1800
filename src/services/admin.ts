import { authService } from './auth'
export const adminService={async roles(){return authService.getRoles()},async verifyAccess(){const roles=await authService.getRoles();return{roles,allowed:roles.includes('admin')}},async requireMfa(){const {data,error}=await authService.getAssuranceLevel();if(error)throw error;return data.currentLevel==='aal2'}}

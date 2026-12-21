/* eslint-disable react-refresh/only-export-components */
import { createContext,useContext } from 'react'
import { useQuery } from '@tanstack/react-query'
import { adminService } from '../services/admin'
import { useAuth } from './AuthContext'
import type { AdminAccess } from '../lib/adminAccess'

type Context = AdminAccess & { can:(permission:string)=>boolean; isAdmin:boolean }
const defaultAccess: Context = {roles:[],permissions:[],allowed:false,isAdmin:false,can:()=>false}
const AdminContext=createContext<Context>(defaultAccess)

export function AdminProvider({children}:{children:React.ReactNode}) {
  const {user}=useAuth()
  const access=useQuery({queryKey:['admin-access',user?.id],queryFn:adminService.verifyAccess,enabled:Boolean(user),retry:false})
  const current=access.data??defaultAccess
  const isAdmin=current.roles.includes('admin')
  return <AdminContext.Provider value={{...current,isAdmin,can:permission=>isAdmin||current.permissions.includes(permission)}}>{children}</AdminContext.Provider>
}
export function useAdmin(){return useContext(AdminContext)}

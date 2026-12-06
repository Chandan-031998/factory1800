/* eslint-disable react-refresh/only-export-components */
import {createContext,useContext} from 'react'
import {useQuery} from '@tanstack/react-query'
import {adminDataService} from '../services/adminData'
import {authService} from '../services/auth'

type AdminAccess={roles:string[];permissions:string[];can:(permission:string)=>boolean;isAdmin:boolean}
const AdminContext=createContext<AdminAccess>({roles:[],permissions:[],can:()=>false,isAdmin:false})
export function AdminProvider({children}:{children:React.ReactNode}){const roles=useQuery({queryKey:['admin','roles'],queryFn:authService.getRoles}),permissions=useQuery({queryKey:['admin','permissions'],queryFn:adminDataService.permissions});const values=permissions.data??[],assigned=roles.data??[],isAdmin=assigned.includes('admin');return <AdminContext.Provider value={{roles:assigned,permissions:values,isAdmin,can:(permission)=>isAdmin&&values.includes(permission)}}>{children}</AdminContext.Provider>}
export function useAdmin(){return useContext(AdminContext)}

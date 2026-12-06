/* eslint-disable react-refresh/only-export-components */
import { createContext, useContext, useEffect, useMemo, useRef, useState } from 'react'
import type { Session, User } from '@supabase/supabase-js'
import { supabase } from '../lib/supabase'
import { cartService } from '../services/cart'
import { wishlistService } from '../services/wishlist'
import { useShopStore } from '../store/useShopStore'

type AuthState={session:Session|null;user:User|null;loading:boolean;sessionExpired:boolean}
const AuthContext=createContext<AuthState>({session:null,user:null,loading:true,sessionExpired:false})

export function AuthProvider({children}:{children:React.ReactNode}){
  const [session,setSession]=useState<Session|null>(null)
  const [loading,setLoading]=useState(Boolean(supabase))
  const [sessionExpired,setSessionExpired]=useState(false)
  const hadSession=useRef(false)
  const hydrate=async()=>{const guest=useShopStore.getState();await Promise.allSettled([cartService.mergeGuest(guest.cart),wishlistService.mergeGuest(guest.wishlist)]);const [cart,wishlist]=await Promise.all([cartService.hydrate(),wishlistService.productIds()]);useShopStore.setState({cart,wishlist})}
  useEffect(()=>{
    if(!supabase)return
    supabase.auth.getSession().then(({data})=>{hadSession.current=Boolean(data.session);setSession(data.session);setLoading(false);if(data.session)void hydrate()})
    const {data:{subscription}}=supabase.auth.onAuthStateChange((event,next)=>{
      if(event==='SIGNED_OUT'&&hadSession.current)setSessionExpired(true)
      if(event==='SIGNED_IN'||event==='TOKEN_REFRESHED')setSessionExpired(false)
      hadSession.current=Boolean(next);setSession(next);setLoading(false)
      if(event==='SIGNED_IN'&&next?.user)void hydrate()
    })
    return()=>subscription.unsubscribe()
  },[])
  const value=useMemo(()=>({session,user:session?.user??null,loading,sessionExpired}),[session,loading,sessionExpired])
  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>
}
export function useAuth(){return useContext(AuthContext)}

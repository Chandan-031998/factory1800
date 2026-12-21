/* eslint-disable react-refresh/only-export-components */
import { createContext, useContext, useEffect, useMemo, useRef, useState } from 'react'
import { useQueryClient } from '@tanstack/react-query'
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
  const client=useQueryClient()
  useEffect(()=>{
    if(!supabase)return
    let active = true
    let currentUser: string | undefined
    let startedFor: string | undefined
    const refreshShop = (id:string)=>{
      if (startedFor === id) return
      startedFor = id
      const saved = useShopStore.getState()
      if (saved.cartOwner && saved.cartOwner !== id) {
        useShopStore.setState({cartOwner:id,cart:[],wishlist:[],recentlyViewed:[],bundleId:null,couponCode:''})
      }
      // Keep session callbacks synchronous. Supabase may hold its Auth lock while invoking them.
      window.setTimeout(async ()=>{
        if (!active || currentUser !== id) return
        try {
          if (!saved.cartOwner) {
            await Promise.all([cartService.mergeGuest(saved.cart,id),wishlistService.mergeGuest(saved.wishlist,id)])
          }
          if (!active || currentUser !== id) return
          const [cart,wishlist] = await Promise.all([cartService.hydrate(id),wishlistService.productIds(id)])
          if (active && currentUser===id) useShopStore.setState({cartOwner:id,cart,wishlist,recentlyViewed:saved.cartOwner===id?saved.recentlyViewed:[]})
        } catch {
          if (active && currentUser===id) startedFor=undefined
        }
      },0)
    }
    const {data:{subscription}}=supabase.auth.onAuthStateChange((event,next)=>{
      if(currentUser && currentUser!==next?.user?.id) {
        client.clear()
        startedFor=undefined
      }
      if(event==='SIGNED_OUT'&&hadSession.current){
        setSessionExpired(true)
        useShopStore.setState({cartOwner:null,cart:[],wishlist:[],recentlyViewed:[],bundleId:null,couponCode:''})
        startedFor=undefined
      }
      if(event==='SIGNED_IN'||event==='TOKEN_REFRESHED')setSessionExpired(false)
      hadSession.current=Boolean(next)
      currentUser=next?.user?.id
      setSession(next)
      setLoading(false)
      if(currentUser) refreshShop(currentUser)
    })
    return()=>{active=false;subscription.unsubscribe()}
  },[client])
  const value=useMemo(()=>({session,user:session?.user??null,loading,sessionExpired}),[session,loading,sessionExpired])
  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>
}
export function useAuth(){return useContext(AuthContext)}

import { create } from 'zustand'
import { persist } from 'zustand/middleware'
import type { CartItem } from '../types'
import { supabase } from '../lib/supabase'
import { cartService } from '../services/cart'
import { wishlistService } from '../services/wishlist'

async function syncCart(variantId: string, quantity: number) { if ((await supabase?.auth.getSession())?.data.session) await cartService.set(variantId, quantity) }
async function syncWishlist(productId: string, saved: boolean) { if ((await supabase?.auth.getSession())?.data.session) await (saved ? wishlistService.add(productId) : wishlistService.remove(productId)) }

interface ShopState {
  cartOwner: string | null
  cart: CartItem[]
  wishlist: string[]
  recentlyViewed: string[]
  bundleId: string | null
  couponCode: string
  cartOpen: boolean
  addToCart: (item: CartItem) => void
  addManyToCart: (items: CartItem[]) => void
  removeFromCart: (productId: string) => void
  updateQuantity: (productId: string, quantity: number) => void
  toggleWishlist: (productId: string) => void
  addRecentlyViewed: (productId: string) => void
  setCartOpen: (open: boolean) => void
  setBundleId: (id: string | null) => void
  setCouponCode: (code: string) => void
  clearCart: () => void
}

export const useShopStore = create<ShopState>()(persist((set) => ({
  cartOwner: null, cart: [], wishlist: [], recentlyViewed: [], bundleId: null, couponCode: '', cartOpen: false,
  addToCart: (item) => set(state => {
    const existing = state.cart.find(entry => entry.variantId === item.variantId)
    const next = {...item,quantity:Math.min(99,(existing?.quantity ?? 0)+item.quantity)}
    void syncCart(next.variantId,next.quantity)
    return {cart:existing ? state.cart.map(entry=>entry.variantId===next.variantId ? next : entry) : [...state.cart,next],cartOpen:true}
  }),
  addManyToCart: (items) => set(state => {
    const cart = new Map(state.cart.map(item=>[item.variantId,item]))
    const updated = new Set<string>()
    for (const item of items) {
      const quantity = Math.min(99,(cart.get(item.variantId)?.quantity ?? 0)+item.quantity)
      cart.set(item.variantId,{...item,quantity})
      updated.add(item.variantId)
    }
    for (const item of cart.values()) {
      if (updated.has(item.variantId)) void syncCart(item.variantId,item.quantity)
    }
    return {cart:[...cart.values()],cartOpen:true}
  }),
  removeFromCart: (id) => set((state) => { const byVariant=state.cart.some((entry)=>entry.variantId===id),item=state.cart.find((entry)=>byVariant?entry.variantId===id:entry.productId===id);if(item)void syncCart(item.variantId,0);return { cart: state.cart.filter((entry) => byVariant?entry.variantId!==id:entry.productId!==id) } }),
  updateQuantity: (id, quantity) => set((state) => { const next=Math.min(99,Math.max(1,quantity)),byVariant=state.cart.some((entry)=>entry.variantId===id),item=state.cart.find((entry)=>byVariant?entry.variantId===id:entry.productId===id);if(item)void syncCart(item.variantId,next);return { cart: state.cart.map((entry) => (byVariant?entry.variantId===id:entry.productId===id) ? { ...entry, quantity: next } : entry) } }),
  toggleWishlist: (productId) => set((state) => { const saved=!state.wishlist.includes(productId);void syncWishlist(productId,saved);return { wishlist: saved ? [...state.wishlist, productId] : state.wishlist.filter((id) => id !== productId) } }),
  addRecentlyViewed: (productId) => set((state) => ({ recentlyViewed: [productId, ...state.recentlyViewed.filter((id) => id !== productId)].slice(0, 8) })),
  setCartOpen: (cartOpen) => set({ cartOpen }),
  setBundleId: (bundleId) => set({ bundleId }),
  setCouponCode: (couponCode) => set({ couponCode }),
  clearCart: () => set({ cart: [], bundleId: null, couponCode: '' })
}), { name: 'fact18-shopping' }))

import { requireSupabase } from '../lib/supabase'

async function currentUserId() {
  const { data, error } = await requireSupabase().auth.getUser()
  if (error) throw error
  if (!data.user) throw new Error('Authentication required.')
  return data.user.id
}

export const shoppingService = {
  async getOrCreateCart() {
    const client = requireSupabase()
    const userId = await currentUserId()
    const existing = await client.from('carts').select('*').eq('user_id', userId).eq('status', 'active').maybeSingle()
    if (existing.error) throw existing.error
    if (existing.data) return existing.data
    const created = await client.from('carts').insert({ user_id: userId }).select().single()
    if (created.error) throw created.error
    return created.data
  },
  async setCartItem(variantId: string, quantity: number) {
    const client = requireSupabase()
    const cart = await this.getOrCreateCart()
    if (quantity <= 0) {
      const { error } = await client.from('cart_items').delete().eq('cart_id', cart.id).eq('variant_id', variantId)
      if (error) throw error
      return
    }
    const { error } = await client.from('cart_items').upsert({ cart_id: cart.id, variant_id: variantId, quantity }, { onConflict: 'cart_id,variant_id' })
    if (error) throw error
  },
  async getOrCreateWishlist() {
    const client = requireSupabase()
    const userId = await currentUserId()
    const existing = await client.from('wishlists').select('*').eq('user_id', userId).eq('name', 'Saved pieces').maybeSingle()
    if (existing.error) throw existing.error
    if (existing.data) return existing.data
    const created = await client.from('wishlists').insert({ user_id: userId }).select().single()
    if (created.error) throw created.error
    return created.data
  },
  async rememberProduct(productId: string) {
    const userId = await currentUserId()
    const { error } = await requireSupabase().from('recently_viewed').upsert({ user_id: userId, product_id: productId, viewed_at: new Date().toISOString() })
    if (error) throw error
  },
}

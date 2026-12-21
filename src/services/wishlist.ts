import { requireSupabase } from '../lib/supabase'

async function userId(){const {data,error}=await requireSupabase().auth.getUser();if(error)throw error;if(!data.user)throw new Error('Authentication required.');return data.user.id}
export const wishlistService={
  async getOrCreate(expectedUser?:string){const client=requireSupabase(),id=await userId();if(expectedUser&&id!==expectedUser)throw new Error('Wishlist session changed.');const existing=await client.from('wishlists').select('*').eq('user_id',id).eq('name','Saved pieces').maybeSingle();if(existing.error)throw existing.error;if(existing.data)return existing.data;const created=await client.from('wishlists').insert({user_id:id}).select().single();if(created.error)throw created.error;return created.data},
  async productIds(expectedUser?:string){const list=await this.getOrCreate(expectedUser);const {data,error}=await requireSupabase().from('wishlist_items').select('product_id').eq('wishlist_id',list.id);if(error)throw error;return data.map((item)=>item.product_id)},
  async add(productId:string,expectedUser?:string){const list=await this.getOrCreate(expectedUser);const {error}=await requireSupabase().from('wishlist_items').upsert({wishlist_id:list.id,product_id:productId});if(error)throw error},
  async remove(productId:string,expectedUser?:string){const list=await this.getOrCreate(expectedUser);const {error}=await requireSupabase().from('wishlist_items').delete().eq('wishlist_id',list.id).eq('product_id',productId);if(error)throw error},
  async mergeGuest(ids:string[],expectedUser?:string){
    if (!ids.length) return
    const list=await this.getOrCreate(expectedUser)
    const items=[...new Set(ids)].map(product_id=>({wishlist_id:list.id,product_id}))
    const {error}=await requireSupabase().from('wishlist_items')
      .upsert(items,{onConflict:'wishlist_id,product_id',ignoreDuplicates:true})
    if(error)throw error
  },
}

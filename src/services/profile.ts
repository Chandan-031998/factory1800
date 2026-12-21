import { requireSupabase } from '../lib/supabase'

export const profileService = {
  async getMine() {
    const { data: user, error: userError } = await requireSupabase().auth.getUser()
    if (userError) throw userError
    if (!user.user) throw new Error('Authentication required.')
    const { data, error } = await requireSupabase().from('profiles').select('*').eq('id', user.user.id).single()
    if (error) throw error
    return data
  },
  async updateMine(values: { full_name?: string | null; phone?: string | null; avatar_path?: string | null; marketing_consent?: boolean }) {
    const { data: user, error: userError } = await requireSupabase().auth.getUser()
    if (userError) throw userError
    if (!user.user) throw new Error('Authentication required.')
    const { data, error } = await requireSupabase().from('profiles').update(values).eq('id', user.user.id).select().single()
    if (error) throw error
    return data
  },
  async addresses() {
    const client = requireSupabase()
    const { data: auth, error: authError } = await client.auth.getUser()
    if (authError || !auth.user) throw authError ?? new Error('Authentication required.')
    const { data, error } = await client.from('addresses').select('*').eq('user_id',auth.user.id).order('is_default', { ascending: false }).order('created_at')
    if (error) throw error
    return data
  },
  async saveAddress(address: {id?:string;label:string;recipient_name:string;phone:string|null;line1:string;line2:string|null;city:string;state:string;postal_code:string;country_code:'IN';is_default:boolean}) {
    const {id,...details}=address
    const {data,error}=await requireSupabase().rpc('manage_my_address',{operation:'save',target:id,details})
    if(error) throw new Error(error.message)
    return data
  },
  async addressAction(id:string,operation:'delete'|'make_default') {
    const {error}=await requireSupabase().rpc('manage_my_address',{operation,target:id})
    if(error) throw new Error(error.message)
  },
  async recentIds() {
    const { data, error } = await requireSupabase().from('recently_viewed').select('product_id').order('viewed_at', { ascending: false }).limit(12)
    if (error) throw error
    return data.map((item) => item.product_id)
  },
  async recordView(productId: string) {
    const { data: user } = await requireSupabase().auth.getUser()
    if (!user.user) return
    const { error } = await requireSupabase().from('recently_viewed').upsert({ user_id: user.user.id, product_id: productId, viewed_at: new Date().toISOString() })
    if (error) throw error
  },
}

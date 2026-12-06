import { requireSupabase } from '../lib/supabase'
export const couponService={async list(){const {data,error}=await requireSupabase().from('coupons').select('*').eq('is_active',true);if(error)throw error;return data}}

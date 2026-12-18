import { requireSupabase } from '../lib/supabase'

export const notificationService = {
  async list() {
    const {data,error}=await requireSupabase().from('notifications').select('id,type,title,body,data,read_at,created_at')
      .order('created_at',{ascending:false}).limit(50)
    if(error) throw error
    return data ?? []
  },
  async markRead(id: string) {
    const {error}=await requireSupabase().rpc('mark_notification_read',{notification_id:id})
    if(error) throw error
  },
  async markAll() {
    const {error}=await requireSupabase().rpc('mark_inbox_read',{scope:'personal'})
    if(error) throw error
  },
}

import { newRequestId } from '../lib/requestId'
import { requireSupabase } from '../lib/supabase'

const CATEGORY_IMAGE_TYPES = new Set(['image/jpeg', 'image/png', 'image/webp', 'image/avif'])
const CATEGORY_IMAGE_LIMIT = 10 * 1024 * 1024

export const storageService = {
  publicUrl(bucket: string, path: string) {
    if (/^(https?:|blob:|data:|\/)/i.test(path)) return path
    return requireSupabase().storage.from(bucket).getPublicUrl(path).data.publicUrl
  },
  async uploadAvatar(userId: string, file: File) {
    const path = `${userId}/avatar-${Date.now()}.${file.name.split('.').pop()}`
    const { error } = await requireSupabase().storage.from('customer-avatars').upload(path, file, { upsert: true })
    if (error) throw error
    return path
  },
  async uploadCategoryImage(categoryId: string, file: File) {
    if (!CATEGORY_IMAGE_TYPES.has(file.type)) throw new Error('Choose a JPEG, PNG, WebP or AVIF image.')
    if (file.size > CATEGORY_IMAGE_LIMIT) throw new Error('Category images must be 10 MB or smaller.')
    const extension = file.name.split('.').pop()?.toLowerCase().replace(/[^a-z0-9]/g, '') || 'jpg'
    const path = `${categoryId}/cover-${newRequestId()}.${extension}`
    const { error } = await requireSupabase().storage.from('category-images').upload(path, file, { cacheControl: '3600' })
    if (error) throw error
    return path
  },
  async removeCategoryImage(path: string) {
    if (!path || /^(https?:|blob:|data:)/i.test(path)) return
    const { error } = await requireSupabase().storage.from('category-images').remove([path])
    if (error) throw error
  },
  async signedUrl(bucket: string, path: string, expiresIn = 300) {
    const { data, error } = await requireSupabase().storage.from(bucket).createSignedUrl(path, expiresIn)
    if (error) throw error
    return data.signedUrl
  },
}

import { useQuery } from '@tanstack/react-query'
import { requireSupabase } from '../../lib/supabase'
import type { SeoSettings } from './metadata.mjs'

export const seoSettingsKey = 'storefront_seo'

export function useSeoSettings() {
  return useQuery({
    queryKey:[seoSettingsKey], retry:false, staleTime:300_000,
    queryFn: async () => {
      const { data,error } = await requireSupabase().from('website_settings').select('value,updated_at')
        .eq('key',seoSettingsKey).maybeSingle()
      if (error) throw error
      return data ? { settings: data.value as SeoSettings, updatedAt:data.updated_at } : null
    },
  })
}

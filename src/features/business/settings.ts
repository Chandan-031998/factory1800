import { useQuery } from '@tanstack/react-query'
import { requireSupabase } from '../../lib/supabase'
import { config, instagramProfile } from '../seo/metadata.mjs'
import { defaultSupportMobile } from './support-contact'
import type { Json } from '../../types/database.types'

export const businessFields = {
  'Brand Information': [
    ['brand_name', 'Brand name', 'text', true], ['tagline', 'Brand tagline', 'text', true],
  ],
  'Parent Company': [
    ['parent_brand', 'Parent brand name', 'text', true], ['legal_name', 'Registered legal name', 'text', true],
    ['parent_website', 'Parent company website', 'url', true], ['constitution', 'Company constitution', 'text', true],
  ],
  'Registered Address': [
    ['registered_office', 'Registered office', 'textarea', true], ['principal_address', 'Principal business address', 'textarea', true],
    ['branch_addresses', 'Branch addresses (one per line)', 'textarea', false], ['return_address', 'Return address', 'textarea', true],
  ],
  'Tax & Registration': [['cin', 'CIN', 'text', true], ['gstin', 'GSTIN (where applicable)', 'text', true]],
  'Customer Support': [
    ['business_email', 'Official business email', 'email', true], ['support_email', 'Customer support email', 'email', true],
    ['support_mobile', 'Customer support mobile', 'tel', true], ['telephone', 'Telephone (landline)', 'tel', true],
    ['fax', 'Fax (where applicable)', 'tel', false], ['support_hours', 'Customer support hours', 'text', true],
  ],
  'Grievance Officer': [
    ['grievance_name', 'Officer name', 'text', true], ['grievance_designation', 'Officer designation', 'text', true],
    ['grievance_email', 'Officer email', 'email', true], ['grievance_mobile', 'Officer contact number', 'tel', true],
    ['grievance_telephone', 'Officer landline', 'tel', true],
  ],
  'Social Media': [
    ['instagram', 'Instagram', 'url', false], ['facebook', 'Facebook', 'url', false],
    ['pinterest', 'Pinterest', 'url', false], ['youtube', 'YouTube', 'url', false],
  ],
} as const

export type BusinessKey = (typeof businessFields)[keyof typeof businessFields][number][0]
export type BusinessIdentity = Record<BusinessKey, string>
export const identityFields = Object.values(businessFields).flat()
const initial = {
  brand_name: 'Factory1800',
  tagline: 'The Art of Draping',
  support_mobile: defaultSupportMobile,
  instagram: config.instagram,
  facebook: config.facebook,
  parent_brand: 'Arha Groups',
  legal_name: 'ARHA GROUPS (OPC) PRIVATE LIMITED',
  parent_website: 'https://arhagroups.com/',
  constitution: 'One Person Company (OPC) Private Limited',
}
export const defaultBusiness = { ...Object.fromEntries(identityFields.map(([key]) => [key, ''])), ...initial } as BusinessIdentity

export function businessIdentity(value: Json | undefined): BusinessIdentity {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return defaultBusiness
  return Object.fromEntries(identityFields.map(([key, , type]) => {
    const field = value[key]
    const valid = typeof field === 'string' && (type !== 'url' || /^https:\/\/[^\s]+$/i.test(field))
    const resolved = valid ? field : defaultBusiness[key]
    return [key, key === 'instagram' ? instagramProfile(resolved) : resolved]
  })) as BusinessIdentity
}

export function companyConstitution(identity: BusinessIdentity) {
  return identity.constitution === 'One Person Company (OPC) Private Limited' ? 'One Person Company' : identity.constitution
}

export const businessQueryKey = ['business-identity'] as const
export function useBusiness() {
  const query = useQuery({
    queryKey: businessQueryKey,
    queryFn: async () => {
      const { data, error } = await requireSupabase().from('website_settings').select('value,updated_at')
        .eq('key', 'business_identity').maybeSingle()
      if (error) throw error
      return data
    },
    staleTime: 300_000,
    retry: false,
  })
  return { identity: businessIdentity(query.data?.value), updatedAt: query.data?.updated_at, query }
}

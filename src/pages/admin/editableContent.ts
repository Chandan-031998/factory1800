import type {AdminResourceTable,AdminRow} from '../../services/adminData'

const editableResources=new Set<AdminResourceTable>([
  'coupons','promotions','homepage_sections','navigation_menus','content_pages','faqs','product_bundles',
])
export const protectedPages=new Set(['privacy','terms','shipping','returns','cancellation','exchange-policy','customisation-policy',
  'grievance-redressal','vendor-terms','intellectual-property-policy','cookie-policy'])
export function canEditResource(resource:AdminResourceTable,row?:AdminRow) {
  return editableResources.has(resource)&&!(resource==='content_pages'&&row&&protectedPages.has(String(row.slug)))
}


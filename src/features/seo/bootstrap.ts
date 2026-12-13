import type { QueryClient } from '@tanstack/react-query'
import { productKeys } from '../../hooks/useCatalog'
import type { ProductSearch } from '../../services/product'
import type { Product } from '../../types'

type CataloguePage = { page:number; pageSize:number; total:number; items:Product[] }
type StorefrontData = {
  path:string
  navigation?: Array<{ label:string; url:string; parent_id:string | null }>
  filters?: { fabrics:string[]; occasions:string[]; colours:string[] }
  categories?: Array<{ id:string; name:string; slug:string }>
  banners?: unknown[]
  listings?: Array<{ options:ProductSearch; data:CataloguePage }>
  product?: Product
}

export function seedStorefront(client:QueryClient, payload:string, pathname:string) {
  let data:StorefrontData
  try { data = JSON.parse(payload) as StorefrontData } catch { return }
  if (!data || data.path !== (pathname.replace(/\/+$/,'') || '/')) return

  // The publication snapshot fills the first render. The mounted query refreshes it.
  const stale = { updatedAt:1 }
  if (data.navigation?.length) client.setQueryData(['navigation'],data.navigation,stale)
  if (data.filters) client.setQueryData(['catalog-filter-options'],data.filters,stale)
  if (data.categories?.length) client.setQueryData(['public-categories'],data.categories,stale)
  if (data.banners?.length) client.setQueryData(['banners'],data.banners,stale)
  for (const listing of data.listings ?? []) client.setQueryData(productKeys.search(listing.options),listing.data,stale)
  if (data.product) client.setQueryData(productKeys.detail(data.product.slug),data.product,stale)
}

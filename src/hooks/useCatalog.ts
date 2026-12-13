import { useQuery } from '@tanstack/react-query'
import { productService, type ProductSearch } from '../services/product'

export const productKeys = {
  search: (options: ProductSearch) => ['products', 'search', options] as const,
  detail: (slug: string) => ['products', 'detail', slug] as const,
  ids: (ids: string[]) => ['products', 'ids', [...ids].sort()] as const,
}

export function useProducts(options: ProductSearch = {}, enabled = true) {
  return useQuery({ queryKey: productKeys.search(options), queryFn: () => productService.search(options), enabled, staleTime: 60_000 })
}
export function useProduct(slug?: string) {
  return useQuery({ queryKey: productKeys.detail(slug ?? ''), queryFn: () => productService.getBySlug(slug!), enabled: Boolean(slug), staleTime: 60_000 })
}
export function useProductsByIds(ids: string[], enabled = true) {
  return useQuery({ queryKey: productKeys.ids(ids), queryFn: () => productService.getByIds(ids), enabled: enabled && ids.length > 0, staleTime: 30_000 })
}

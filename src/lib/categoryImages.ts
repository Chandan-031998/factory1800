import { storageService } from '../services/storage'

export const categoryFallbacks: Record<string, string> = {
  sarees: '/images/product-1.webp',
  blouses: '/images/product-3.webp',
  jewellery: '/images/product-5.webp',
  accessories: '/images/product-6.webp',
  'saree-essentials': '/images/product-7.webp',
}

export const storefrontCategorySlugs = Object.keys(categoryFallbacks)

export function categoryFallback(slug: string) {
  return categoryFallbacks[slug] ?? '/images/product-1.webp'
}

export function categoryImage(slug: string, path?: string | null) {
  if (!path || (Object.hasOwn(categoryFallbacks, slug) && path === `defaults/${slug}.jpg`)) {
    return categoryFallback(slug)
  }
  return storageService.publicUrl('category-images', path)
}

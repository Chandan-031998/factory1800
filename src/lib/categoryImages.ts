export const categoryFallbacks: Record<string, string> = {
  sarees: '/images/product-1.jpg',
  blouses: '/images/product-3.jpg',
  jewellery: '/images/product-5.jpg',
  accessories: '/images/product-6.jpg',
  'saree-essentials': '/images/product-7.jpg',
}

export const storefrontCategorySlugs = Object.keys(categoryFallbacks)

export function categoryFallback(slug: string) {
  return categoryFallbacks[slug] ?? '/images/product-1.jpg'
}

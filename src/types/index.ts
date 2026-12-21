export type Category = 'Sarees' | 'Blouses' | 'Jewellery' | 'Accessories' | 'Saree Essentials'

export interface Product {
  id: string
  externalId: string
  variantId: string
  slug: string
  name: string
  category: Category
  subcategory: string
  collection: string
  fabric: string
  occasion: string
  colour: string
  colours: string[]
  sizes: string[]
  seoTitle?: string
  seoDescription?: string
  originalPrice?: number
  sponsored?: boolean
  countryOfOrigin?: string
  importerName?: string
  importerDetails?: string
  price: number
  image: string
  alternateImage: string
  images?: string[]
  gallery?: Array<{url:string;alt:string;variantId:string|null}>
  description: string
  care: string
  available: boolean
  isNew: boolean
  isBestseller: boolean
  matchingIds: string[]
  variants: ProductVariant[]
}

export interface ProductVariant { id:string;sku:string;title:string|null;price:number;originalPrice?:number;size:string|null;colour:string|null;colourHex:string|null;available:boolean }

export interface CartItem { productId: string; variantId: string; quantity: number; colour: string; size?: string }

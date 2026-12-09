import type { Product } from '../../types'

export const studioPath = '/custom-studio'
export const submissionMessage = 'Online request submission will be available in Phase 2. Your request has not been sent.'

export const requestTypes = [
  { value: 'existing', label: 'Customise an existing product' },
  { value: 'original', label: 'Create your own design' },
] as const
export type RequestType = (typeof requestTypes)[number]['value']

export interface StudioField {
  id: string
  label: string
  type: 'text' | 'textarea' | 'number' | 'select' | 'multiselect' | 'radio' | 'checkbox' | 'colour' | 'measurement'
  options?: readonly string[]
  hint?: string
  min?: number
  required?: boolean
}

const fabric = ['Silk', 'Cotton', 'Linen', 'Georgette', 'Chiffon', 'Velvet', 'Other']
const sizes = ['XS', 'S', 'M', 'L', 'XL', 'XXL', '3XL', 'Other']
const embellishments = ['Hand embroidery', 'Machine embroidery', 'Beadwork', 'Mirror work']
const applique: StudioField = { id: 'embroidery', label: 'Embroidery', type: 'multiselect', options: embellishments }
const sareeFields: readonly StudioField[] = [
  { id: 'sareeType', label: 'Saree type', type: 'select', options: ['Traditional drape', 'Pre-stitched', 'Half saree', 'Other'] },
  { id: 'fabric', label: 'Fabric', type: 'select', options: fabric },
  { id: 'primaryColour', label: 'Primary colour', type: 'colour' },
  { id: 'secondaryColour', label: 'Secondary colour', type: 'colour' },
  { id: 'borderDesign', label: 'Border design', type: 'text' },
  { id: 'borderWidth', label: 'Border width (cm)', type: 'measurement' },
  { id: 'pallu', label: 'Pallu design', type: 'text' },
  { id: 'zariType', label: 'Zari type', type: 'select', options: ['Gold tone', 'Silver tone', 'Antique tone', 'No zari', 'Other'] },
  applique,
  { id: 'motifs', label: 'Motifs and patterns', type: 'text' },
  { id: 'sareeLength', label: 'Saree length (m)', type: 'measurement' },
  { id: 'blousePiece', label: 'Blouse piece requirement', type: 'radio', options: ['Include a blouse piece', 'Saree only'] },
]

const apparelFields: readonly StudioField[] = [
  { id: 'apparelType', label: 'Apparel type', type: 'text' },
  { id: 'fabric', label: 'Fabric', type: 'select', options: fabric },
  { id: 'colour', label: 'Colour', type: 'colour' },
  { id: 'size', label: 'Size', type: 'select', options: [...sizes, 'Custom'] },
  { id: 'fit', label: 'Fit', type: 'select', options: ['Fitted', 'Regular', 'Relaxed', 'Oversized'] },
  { id: 'neck', label: 'Neck design', type: 'text' },
  { id: 'sleeve', label: 'Sleeve design', type: 'text' },
  { id: 'length', label: 'Garment length preference', type: 'text', hint: 'For example, cropped, ankle length or floor length.' },
  { id: 'pattern', label: 'Pattern', type: 'text' },
  { id: 'printing', label: 'Printing', type: 'text' },
  applique,
  { id: 'stitching', label: 'Stitching preferences', type: 'textarea' },
]

const accessoryFields: readonly StudioField[] = [
  { id: 'material', label: 'Material', type: 'text' },
  { id: 'colour', label: 'Colour', type: 'colour' },
  { id: 'size', label: 'Size', type: 'text' },
  { id: 'finish', label: 'Finish', type: 'text' },
  { id: 'design', label: 'Design preference', type: 'textarea' },
  { id: 'stones', label: 'Stone requirements', type: 'text' },
  { id: 'engraving', label: 'Engraving', type: 'text' },
  { id: 'designNotes', label: 'Additional instructions', type: 'textarea' },
]

const generalFields: readonly StudioField[] = [
  { id: 'material', label: 'Material', type: 'text' },
  { id: 'colour', label: 'Colour', type: 'colour' },
  { id: 'dimensions', label: 'Size or dimensions', type: 'text' },
  { id: 'design', label: 'Design preference', type: 'textarea' },
]

const bodyMeasurements: readonly StudioField[] = [
  { id: 'bust', label: 'Chest / bust', type: 'measurement' },
  { id: 'waist', label: 'Waist', type: 'measurement' },
  { id: 'hip', label: 'Hip', type: 'measurement' },
  { id: 'shoulder', label: 'Shoulder', type: 'measurement' },
  { id: 'sleeveLength', label: 'Sleeve length', type: 'measurement' },
  { id: 'garmentLength', label: 'Garment length', type: 'measurement' },
]

export const measurementModes = ['Standard size', 'Custom size'] as const
export const standardSizes = sizes
export const measurementUnits = ['cm', 'in'] as const

export interface StudioCategory {
  id: string
  label: string
  subcategories: readonly string[]
  fields: readonly StudioField[]
  measurements?: readonly StudioField[]
  catalogue?: { slug: string; label: Product['category'] }
}

const apparel = { fields: apparelFields, measurements: bodyMeasurements }
export const studioCategories: readonly StudioCategory[] = [
  { id: 'sarees', label: 'Sarees', subcategories: ['Silk sarees', 'Cotton sarees', 'Embroidered sarees', 'Pre-stitched sarees'], fields: sareeFields, catalogue: { slug: 'sarees', label: 'Sarees' } },
  { id: 'blouses', label: 'Blouses', subcategories: ['Saree blouse', 'Occasion blouse', 'Everyday blouse'], ...apparel, catalogue: { slug: 'blouses', label: 'Blouses' } },
  { id: 'kurtis', label: 'Kurtis', subcategories: ['Straight-cut', 'A-line', 'Anarkali'], ...apparel },
  { id: 'lehengas', label: 'Lehengas', subcategories: ['Bridal', 'Festive', 'Lehenga set'], ...apparel },
  { id: 'dresses', label: 'Dresses', subcategories: ['Casual', 'Occasion', 'Gown'], ...apparel },
  { id: 'womens-apparel', label: 'Women’s apparel', subcategories: ['Tops', 'Trousers', 'Co-ords', 'Outerwear'], ...apparel },
  { id: 'mens-apparel', label: 'Men’s apparel', subcategories: ['Kurtas', 'Shirts', 'Trousers', 'Occasion wear'], ...apparel },
  { id: 'kids-apparel', label: 'Kids’ apparel', subcategories: ['Everyday wear', 'Festive wear', 'Sets'], ...apparel },
  { id: 'jewellery', label: 'Jewellery', subcategories: ['Earrings', 'Necklaces', 'Rings', 'Bangles'], fields: accessoryFields, catalogue: { slug: 'jewellery', label: 'Jewellery' } },
  { id: 'accessories', label: 'Accessories', subcategories: ['Belts', 'Scarves', 'Hair accessories'], fields: accessoryFields, catalogue: { slug: 'accessories', label: 'Accessories' } },
  { id: 'handbags', label: 'Handbags', subcategories: ['Clutches', 'Totes', 'Crossbody bags'], fields: accessoryFields },
  { id: 'footwear', label: 'Footwear', subcategories: ['Flats', 'Sandals', 'Heels', 'Juttis'], fields: accessoryFields },
  { id: 'watches', label: 'Watches', subcategories: ['Dress watches', 'Everyday watches', 'Watch straps'], fields: accessoryFields },
  { id: 'other', label: 'Other products', subcategories: ['Saree essentials', 'Other'], fields: generalFields, catalogue: { slug: 'saree-essentials', label: 'Saree Essentials' } },
]

export const getStudioCategory = (id: string) => studioCategories.find((category) => category.id === id)
export const getProductStudioCategory = (product: Product) => studioCategories.find((category) => category.catalogue?.label === product.category)

export const selectOptions = (options: readonly string[]) => options.map((value) => ({ value, label: value }))

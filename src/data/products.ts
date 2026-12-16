import type { Category, Product } from '../types'

type Seed = [string, Category, string, string, string, string, number]

const sarees: Seed[] = [
  ['Royal Maroon Banarasi Saree', 'Sarees', 'Banarasi', 'Banarasi', 'Wedding', 'Maroon', 12990],
  ['Emerald Temple Kanjivaram', 'Sarees', 'Kanjivaram', 'Heritage Silks', 'Wedding', 'Emerald', 18990],
  ['Rose Dawn Organza Saree', 'Sarees', 'Organza', 'New Season', 'Party', 'Rose', 6290],
  ['Ivory Zari Linen Saree', 'Sarees', 'Linen', 'Everyday Icons', 'Office Wear', 'Ivory', 4990],
  ['Midnight Mysore Silk Saree', 'Sarees', 'Mysore Silk', 'Heritage Silks', 'Festive', 'Navy', 8990],
  ['Saffron Handloom Cotton', 'Sarees', 'Cotton', 'Handloom Stories', 'Everyday', 'Saffron', 3290],
  ['Blush Garden Chiffon Saree', 'Sarees', 'Chiffon', 'Soft Occasions', 'Party', 'Blush', 4290],
  ['Wine Embroidered Georgette', 'Sarees', 'Georgette', 'Evening Edit', 'Reception', 'Wine', 7490],
  ['Lotus Pink Kanjivaram', 'Sarees', 'Kanjivaram', 'Bridal Edit', 'Bridal', 'Pink', 22990],
  ['Antique Gold Banarasi', 'Sarees', 'Banarasi', 'Bridal Edit', 'Bridal', 'Gold', 24990],
  ['Indigo Blockprint Cotton', 'Sarees', 'Cotton', 'Everyday Icons', 'Casual', 'Indigo', 2990],
  ['Sage Border Linen Saree', 'Sarees', 'Linen', 'Modern Classics', 'Office Wear', 'Sage', 5290],
  ['Pearl White Organza', 'Sarees', 'Organza', 'Modern Classics', 'Engagement', 'White', 6790],
  ['Ruby Drape Designer Saree', 'Sarees', 'Designer Sarees', 'Signature', 'Reception', 'Ruby', 13990],
  ['Teal Pleated Pre-Draped Saree', 'Sarees', 'Pre-Draped Sarees', 'Signature', 'Party', 'Teal', 9990],
  ['Cobalt Chanderi Silk Saree', 'Sarees', 'Handloom', 'Handloom Stories', 'Festive', 'Cobalt', 7890],
  ['Ochre Tissue Silk Saree', 'Sarees', 'Designer Sarees', 'Festive Light', 'Festive', 'Ochre', 10990],
  ['Lavender Floral Organza', 'Sarees', 'Organza', 'New Season', 'Engagement', 'Lavender', 6990],
  ['Charcoal Silver Linen', 'Sarees', 'Linen', 'Modern Classics', 'Office Wear', 'Charcoal', 5890],
  ['Coral Leheriya Georgette', 'Sarees', 'Georgette', 'Celebration', 'Festive', 'Coral', 5490],
  ['Forest Green Mysore Silk', 'Sarees', 'Mysore Silk', 'Heritage Silks', 'Traditional', 'Forest', 9490],
  ['Powder Blue Chiffon Saree', 'Sarees', 'Chiffon', 'Soft Occasions', 'Party', 'Blue', 3990],
  ['Vermilion Bridal Kanjivaram', 'Sarees', 'Bridal', 'Bridal Edit', 'Bridal', 'Red', 28990],
  ['Sandstone Handloom Saree', 'Sarees', 'Handloom', 'Handloom Stories', 'Everyday', 'Beige', 5990]
]

const complements: Seed[] = [
  ['Maroon Zari Designer Blouse', 'Blouses', 'Designer Blouses', 'Signature', 'Wedding', 'Maroon', 2990],
  ['Emerald Silk Readymade Blouse', 'Blouses', 'Readymade Blouses', 'Heritage Silks', 'Festive', 'Emerald', 2490],
  ['Ivory Embroidered Blouse', 'Blouses', 'Embroidered Blouses', 'Modern Classics', 'Reception', 'Ivory', 3490],
  ['Gold Tissue Silk Blouse', 'Blouses', 'Silk Blouses', 'Bridal Edit', 'Bridal', 'Gold', 3990],
  ['Indigo Cotton Blouse', 'Blouses', 'Cotton Blouses', 'Everyday Icons', 'Everyday', 'Indigo', 1490],
  ['Ruby Sleeveless Blouse', 'Blouses', 'Designer Blouses', 'Evening Edit', 'Party', 'Ruby', 2790],
  ['Temple Drop Earrings', 'Jewellery', 'Earrings', 'Temple Edit', 'Wedding', 'Gold', 1790],
  ['Pearl Crescent Jhumkas', 'Jewellery', 'Jhumkas', 'New Season', 'Festive', 'Pearl', 1290],
  ['Antique Lakshmi Necklace', 'Jewellery', 'Temple Jewellery', 'Temple Edit', 'Bridal', 'Gold', 4990],
  ['Emerald Choker Necklace', 'Jewellery', 'Chokers', 'Evening Edit', 'Reception', 'Emerald', 3290],
  ['Ruby Heritage Bangles', 'Jewellery', 'Bangles', 'Heritage Silks', 'Wedding', 'Ruby', 1990],
  ['Gold Lotus Jewellery Set', 'Jewellery', 'Jewellery Sets', 'Bridal Edit', 'Bridal', 'Gold', 6990],
  ['Pearl Vine Necklace', 'Jewellery', 'Necklaces', 'Soft Occasions', 'Engagement', 'Pearl', 2890],
  ['Antique Waist Belt', 'Accessories', 'Waist Belts', 'Temple Edit', 'Bridal', 'Gold', 2490],
  ['Burgundy Velvet Potli', 'Accessories', 'Potli Bags', 'Evening Edit', 'Wedding', 'Burgundy', 1790],
  ['Emerald Zari Potli', 'Accessories', 'Potli Bags', 'Heritage Silks', 'Festive', 'Emerald', 1890],
  ['Pearl Hair Pin Set', 'Accessories', 'Hair Accessories', 'Soft Occasions', 'Wedding', 'Pearl', 890],
  ['Gold Floral Hair Chain', 'Accessories', 'Hair Accessories', 'Bridal Edit', 'Bridal', 'Gold', 1490],
  ['Rose Embroidered Clutch', 'Accessories', 'Ethnic Clutches', 'New Season', 'Party', 'Rose', 1990],
  ['Classic Saree Shapewear', 'Saree Essentials', 'Saree Shapewear', 'Essentials', 'Everyday', 'Beige', 1290],
  ['Cotton Petticoat — Maroon', 'Saree Essentials', 'Petticoats', 'Essentials', 'Everyday', 'Maroon', 790],
  ['Silk Finish Petticoat — Ivory', 'Saree Essentials', 'Petticoats', 'Essentials', 'Wedding', 'Ivory', 990],
  ['Antique Floral Saree Pins', 'Saree Essentials', 'Saree Pins', 'Essentials', 'Festive', 'Gold', 490],
  ['Pearl Brooch Set', 'Saree Essentials', 'Brooches', 'Essentials', 'Wedding', 'Pearl', 690],
  ['Pleating Clip Set', 'Saree Essentials', 'Pleating Clips', 'Essentials', 'Everyday', 'Gold', 399],
  ['Ruby Stone Maang Tikka', 'Jewellery', 'Maang Tikka', 'Bridal Edit', 'Bridal', 'Ruby', 1590],
  ['Textured Gold Bracelet', 'Jewellery', 'Bracelets', 'Modern Classics', 'Party', 'Gold', 1390],
  ['Midnight Beaded Clutch', 'Accessories', 'Ethnic Clutches', 'Evening Edit', 'Reception', 'Navy', 2290],
  ['Jasmine Gajra Hair Set', 'Accessories', 'Hair Accessories', 'Traditional', 'Wedding', 'White', 599],
  ['Crimson Bindi Collection', 'Accessories', 'Bindis', 'Essentials', 'Traditional', 'Crimson', 299],
  ['Champagne Embellished Flats', 'Accessories', 'Ethnic Footwear', 'Celebration', 'Wedding', 'Champagne', 2490]
]

const palette: Record<string, string> = { Maroon: '#760F2B', Emerald: '#254638', Rose: '#C98E94', Ivory: '#EADFCF', Navy: '#26314D', Saffron: '#C67722', Blush: '#E8C8C8', Wine: '#5D1D32', Pink: '#D45C7B', Gold: '#BFA36B', Indigo: '#304A78', Sage: '#9DA68A', White: '#F7F3EC', Ruby: '#9B1735', Teal: '#25706B', Cobalt: '#355AA5', Ochre: '#B57A26', Lavender: '#B6A0C8', Charcoal: '#353132', Coral: '#D97968', Forest: '#254638', Blue: '#8EAEC8', Red: '#A5162E', Beige: '#CDBEAD', Pearl: '#E9E1D3', Burgundy: '#760F2B', Crimson: '#9E1B32', Champagne: '#D4BD8B' }

const makeSlug = (name: string) => name.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/(^-|-$)/g, '')
const allSeeds = [...sarees, ...complements]

export const products: Product[] = allSeeds.map((seed, index) => {
  const [name, category, subcategory, collection, occasion, colour, price] = seed
  const isSaree = category === 'Sarees'
  return {
    id: `F18-${String(index + 1).padStart(3, '0')}`,
    externalId: `F18-${String(index + 1).padStart(3, '0')}`,
    variantId: `F18-${String(index + 1).padStart(3, '0')}-DEFAULT`,
    variants: [{id:`F18-${String(index + 1).padStart(3, '0')}-DEFAULT`,sku:`F18-${String(index + 1).padStart(3, '0')}`,title:'Default',price,size:null,colour,colourHex:palette[colour]??null,available:index%17!==0}],
    slug: makeSlug(name), name, category, subcategory, collection,
    fabric: isSaree ? subcategory.replace(' Sarees', '') : category === 'Blouses' ? subcategory.replace(' Blouses', '') : 'Artisanal finish',
    occasion, colour,
    colours: [palette[colour] ?? '#760F2B', '#BFA36B', '#FCF8F2'],
    sizes: category === 'Blouses' || subcategory === 'Saree Shapewear' || subcategory === 'Ethnic Footwear' ? ['S', 'M', 'L', 'XL'] : [],
    originalPrice: index % 3 === 0 ? Math.ceil(price * 1.18 / 100) * 100 : undefined,
    price,
    image: `/images/product-${(index % 8) + 1}.webp`,
    alternateImage: `/images/product-${((index + 3) % 8) + 1}.webp`,
    description: `${name} brings a considered balance of traditional detail and contemporary ease to the factory1800 wardrobe. Designed for ${occasion.toLowerCase()} dressing and effortless coordination.`,
    care: isSaree ? 'Dry clean recommended. Store folded in a breathable cotton cover.' : 'Wipe gently with a soft dry cloth and store separately.',
    available: index % 17 !== 0,
    isNew: index < 12 || index % 9 === 0,
    isBestseller: index % 5 === 0,
    matchingIds: []
  }
})

const matchIds = ['F18-025', 'F18-031', 'F18-033', 'F18-035', 'F18-039', 'F18-044', 'F18-045']
products.filter((p) => p.category === 'Sarees').forEach((p) => { p.matchingIds = matchIds })

export const categories = [
  { name: 'Sarees', path: '/sarees', image: '/images/product-1.webp' },
  { name: 'Blouses', path: '/blouses', image: '/images/product-3.webp' },
  { name: 'Jewellery', path: '/jewellery', image: '/images/product-5.webp' },
  { name: 'Saree Essentials', path: '/saree-essentials', image: '/images/product-7.webp' },
  { name: 'Bags', path: '/accessories?subcategory=Potli%20Bags', image: '/images/product-6.webp' },
  { name: 'Accessories', path: '/accessories', image: '/images/product-8.webp' }
]

export const occasions = ['Wedding', 'Festive', 'Everyday', 'Office Wear', 'Party', 'Bridal']
export const fabrics = ['Mysore Silk', 'Kanjivaram', 'Banarasi', 'Cotton', 'Linen', 'Organza', 'Georgette', 'Chiffon']

export const formatPrice = (value: number) => new Intl.NumberFormat('en-IN', { style: 'currency', currency: 'INR', maximumFractionDigits: 0 }).format(value)

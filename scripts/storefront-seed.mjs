import { localProductImage } from '../src/features/seo/storefront-images.mjs'
import { config } from '../src/features/seo/metadata.mjs'
import { collectionQuery, homeNewArrivals, homeBestsellers } from '../src/features/seo/collection-query.mjs'

export function storefrontProduct(product) {
  const images = (product.images ?? []).map(image => image.startsWith(config.origin + '/') ? image.slice(config.origin.length) : image).map(localProductImage)
  const disclosure = product.disclosure
  const variants = (product.variants ?? []).map(variant => ({
    ...variant, originalPrice:disclosure?.priorPrices?.[variant.id] === undefined ? undefined : disclosure.priorPrices[variant.id] / 100,
  }))
  const selected = variants.find(variant=>variant.available) ?? variants[0]
  return {
    id:product.id, externalId:product.externalId, slug:product.slug, name:product.name, category:product.category,
    subcategory:product.subcategory, collection:product.collection, fabric:product.fabric, occasion:product.occasion,
    colour:selected?.colour ?? product.colour, variants, variantId:selected?.id ?? '',
    colours:[...new Set(variants.map(variant=>variant.colourHex).filter(Boolean))],
    sizes:variants.map(variant=>variant.size).filter(Boolean),
    price:product.price, originalPrice:selected?.price === product.price ? selected.originalPrice : undefined,
    available:product.available, image:images[0] ?? '/images/product-1.webp',
    alternateImage:images[1] ?? images[0] ?? '/images/product-1.webp', images,
    description:product.description, care:product.care, seoTitle:product.seoTitle, seoDescription:product.seoDescription,
    isNew:product.isNew, isBestseller:product.isBestseller, matchingIds:product.matchingIds ?? [],
    sponsored:disclosure?.sponsored, countryOfOrigin:disclosure?.countryOfOrigin, importerName:disclosure?.importerName,
    importerDetails:disclosure?.importerDetails,
  }
}

function listing(options, products) {
  return { options, data:{page:1,pageSize:options.pageSize,total:products.length,
    items:products.slice(0,options.pageSize).map(storefrontProduct)} }
}

export function storefrontSeed(route, snapshot, categoryStock) {
  const path = route.meta.path
  const data = {
    path, navigation:snapshot.navigation,
    ...(path==='/' && { banners:snapshot.banners }),
  }
  // An offline build has no verified catalogue and must wait for the live lookup.
  if (snapshot.source === 'offline') return data
  if (route.product) data.product = storefrontProduct(route.product)
  if (route.type==='categories' && path!=='/complete-the-look') {
    data.listings = [listing(collectionQuery(path),categoryStock(path))]
    data.filters = snapshot.filters
    if (path.startsWith('/categories/')) data.categories = snapshot.categories
  }
  if (path==='/') {
    const newItems = snapshot.products.filter(product=>product.isNew)
      .sort((a,b)=>String(b.publishedAt??'').localeCompare(String(a.publishedAt??'')))
    data.listings = [listing(homeNewArrivals,newItems),listing(homeBestsellers,categoryStock('/bestsellers'))]
  }
  return data
}

const primary = new Set(['sarees','blouses','jewellery','accessories','saree-essentials'])

export function collectionQuery(path, params = new URLSearchParams()) {
  const name = path.replace(/^\//, '')
  const category = name.startsWith('categories/') ? name.slice('categories/'.length) :
    primary.has(name) ? name : undefined
  return {
    page: Number(params.get('page') ?? 1), pageSize: 24, category,
    newOnly: path === '/new-arrivals', bestsellersOnly: path === '/bestsellers',
    query: params.get('query') ?? undefined, fabric: params.get('fabric') ?? undefined,
    occasion: params.get('occasion') ?? undefined, colour: params.get('colour') ?? undefined,
    collection: params.get('collection') ?? undefined, subcategory: params.get('subcategory') ?? undefined,
    maxPrice: params.get('maxPrice') ? Number(params.get('maxPrice')) : undefined,
    sort: params.get('sort') ?? 'recommended',
  }
}

export const homeNewArrivals = { newOnly:true, pageSize:8, sort:'new' }
export const homeBestsellers = { bestsellersOnly:true, pageSize:8 }

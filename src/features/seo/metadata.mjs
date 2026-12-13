import config from './config.json' with { type: 'json' }

export { config }
const { origin, brand } = config
const absolute = (value) => new URL(value, origin).href
const reference = (fragment) => ({ '@id': absolute('/#' + fragment) })
export const cleanPath = (path) => path.replace(/\/+$/, '') || '/'
export const pathMeta = (path) => config.pages[path] ?? config.categories[path]
export const privatePath = (path) => Object.hasOwn(config.privatePages, path) ||
  /^\/(admin|seller|vendor|account|auth)(\/|$)/.test(path)
export const categoryPath = (category) => {
  const slug = String(category ?? '').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '')
  if (!slug) return '/products'
  return Object.hasOwn(config.categories, '/' + slug) ? '/' + slug : '/categories/' + slug
}

export function textSummary(value = '') {
  const entities = { amp: '&', quot: '"', apos: "'", nbsp: ' ', lt: '<', gt: '>' }
  return String(value).replace(/<[^>]*>/g, ' ').replace(/&(amp|quot|apos|nbsp|lt|gt|#39);/g,
    (_, entity) => entities[entity] ?? "'").replace(/\s+/g, ' ').trim()
}

export function productDescription(product) {
  const summary = textSummary(product.description)
  const facts = [...new Set([product.fabric, product.colour, product.occasion].filter(Boolean))]
  const details = facts.filter(fact => !summary.toLowerCase().includes(fact.toLowerCase()))
  const combined = [summary || product.name, details.length ? details.join(' · ') : ''].filter(Boolean).join(' ')
  if (combined.length <= 158) return combined
  return combined.slice(0, 156).replace(/\s+\S*$/, '') + '…'
}

export function safeImage(value, fallback = config.socialImage) {
  if (typeof value === 'string') {
    if (/^\/(?!\/)[\w/-]+\.(?:jpe?g|png|webp|avif)$/i.test(value)) return absolute(value)
    try {
      const url = new URL(value)
      if (url.protocol === 'https:' && !url.username && !url.password &&
        (url.origin === origin || (url.hostname.endsWith('.supabase.co') &&
        url.pathname.startsWith('/storage/v1/object/public/')))) return url.href
    } catch { /* Default to the approved social image. */ }
  }
  return absolute(fallback)
}

export function makeMetadata(path, details = {}, business = {}, settings = {}) {
  path = cleanPath(path)
  const defaults = pathMeta(path)
  const override = settings.pages?.[path]
  const title = override?.title?.trim() || details.title || defaults?.[1] || (details.heading ? details.heading + ' | ' + brand : brand)
  const description = textSummary(override?.description?.trim() || details.description || defaults?.[2] || '')
  const noindex = privatePath(path) || Boolean(details.noindex) || override?.noindex === true
  return {
    path, title, description, heading: details.heading || defaults?.[0] || title,
    canonical: absolute(path), robots: noindex ? 'noindex, follow' : 'index, follow, max-image-preview:large',
    image: safeImage(override?.image || details.image || settings.socialImage),
    imageAlt: details.imageAlt || (details.image ? details.heading : brand + ' · ' + config.tagline),
    siteName: brand, locale: 'en_IN', type: details.type ?? 'website', noindex, business,
  }
}

export function instagramProfile(value) {
  return value == null || /^https:\/\/(?:www\.)?instagram\.com\/factory\.1800\/?$/i.test(value)
    ? config.instagram
    : value
}

export function socialProfiles(business = {}) {
  return [
    ['Instagram', instagramProfile(business.instagram)],
    ['Facebook', business.facebook ?? config.facebook],
    ['Pinterest', business.pinterest],
    ['YouTube', business.youtube],
  ].filter(([, url]) => typeof url === 'string' && /^https:\/\/[^\s]+$/i.test(url))
}

export function makeSchema(meta, { product, category, items, breadcrumbs } = {}) {
  if (meta.noindex) return null
  const business = meta.business
  const store = {
    '@type': 'OnlineStore', '@id': reference('store')['@id'], name: brand, legalName: config.legalName,
    url: absolute('/'), logo: absolute(config.logo), brand: reference('brand'), subjectOf: reference('website'),
    sameAs: socialProfiles(business).map(([,url]) => url),
    address: business.registered_office ? {
      '@type': 'PostalAddress', streetAddress: business.registered_office, addressCountry: 'IN',
    } : undefined,
    contactPoint: [
      { contactType: 'customer service', email: business.support_email, telephone: business.support_mobile || business.telephone },
      { contactType: 'grievance redressal', email: business.grievance_email, telephone: business.grievance_mobile || business.grievance_telephone },
    ].filter(point => point.email || point.telephone).map(point => ({ '@type': 'ContactPoint', ...point })),
  }
  const parent = {
    '@type': 'Organization', '@id': reference('operator')['@id'], name: config.parent,
    legalName: config.legalName, url: config.parentUrl, brand: reference('brand'),
  }
  const graph = [
    store, parent,
    { '@type': 'Brand', '@id': reference('brand')['@id'], name: brand, slogan: config.tagline, url: absolute('/'), logo: absolute(config.logo) },
    {
      '@type': 'WebSite', '@id': reference('website')['@id'], url: absolute('/'), name: brand,
      alternateName: config.websiteNames, publisher: reference('operator'), inLanguage: 'en-IN',
    },
    {
      '@type': category ? 'CollectionPage' : 'WebPage', '@id': meta.canonical + '#webpage',
      url: meta.canonical, name: meta.title, description: meta.description, isPartOf: reference('website'),
      about: reference('brand'), inLanguage: 'en-IN',
      mainEntity: product ? { '@id': meta.canonical + '#product' } : items?.length ? { '@id': meta.canonical + '#items' } : undefined,
      breadcrumb: breadcrumbs?.length > 1 ? { '@id': meta.canonical + '#breadcrumb' } : undefined,
    },
  ]
  if (breadcrumbs?.length > 1) graph.push({
    '@type': 'BreadcrumbList', '@id': meta.canonical + '#breadcrumb',
    itemListElement: breadcrumbs.map(({ name, path }, index) => ({
      '@type': 'ListItem', position: index + 1, name, item: absolute(path),
    })),
  })
  if (items?.length) graph.push({
    '@type': 'ItemList', '@id': meta.canonical + '#items',
    itemListElement: items.map((item, index) => ({
      '@type': 'ListItem', position: index + 1, url: absolute('/products/' + item.slug), name: item.name,
    })),
  })
  if (product) {
    const selected = product.variants?.find(variant => variant.available) ?? product.variants?.[0]
    const price = selected?.price ?? product.price
    const images = [...new Set((product.images ?? []).filter(Boolean).map(url => safeImage(url, config.logo)))]
    graph.push({
      '@type': 'Product', '@id': meta.canonical + '#product', url: meta.canonical, name: product.name,
      description: textSummary(product.description) || meta.description, brand: reference('brand'),
      sku: selected?.sku || product.externalId || undefined, image: images.length ? images : undefined,
      color: product.colour || undefined, material: product.fabric || undefined,
      offers: Number.isFinite(price) && price >= 0 && images.length ? {
        '@type': 'Offer', url: meta.canonical, price, priceCurrency: 'INR', seller: reference('operator'),
        availability: 'https://schema.org/' + (selected ? selected.available ? 'InStock' : 'OutOfStock' : product.available ? 'InStock' : 'OutOfStock'),
      } : undefined,
    })
  }
  return { '@context': 'https://schema.org', '@graph': graph }
}

export function headFields(meta) {
  return {
    description: meta.description, robots: meta.robots,
    'og:title': meta.title, 'og:description': meta.description, 'og:url': meta.canonical,
    'og:site_name': meta.siteName, 'og:locale': meta.locale, 'og:type': meta.type, 'og:image': meta.image,
    'og:image:alt': meta.imageAlt, 'og:image:width': meta.image === absolute(config.socialImage) ? '1200' : undefined,
    'og:image:height': meta.image === absolute(config.socialImage) ? '630' : undefined,
    'twitter:card': 'summary_large_image', 'twitter:title': meta.title, 'twitter:description': meta.description,
    'twitter:image': meta.image, 'twitter:image:alt': meta.imageAlt,
  }
}

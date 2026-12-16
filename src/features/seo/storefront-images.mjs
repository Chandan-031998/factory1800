export const heroImageSizes = '(max-width: 760px) 1333px, max(100vw, 1000px)'

export function heroWebpSrcSet(source) {
  const stem = /^\/images\/(hero(?:-[234])?)\.jpg$/.exec(source)?.[1]
  if (!stem) return undefined
  return [640, 1280, 1672].map(width => `/images/optimized/${stem}-${width}.webp ${width}w`).join(', ')
}

export function localProductImage(source) {
  return source.replace(/^(\/images\/product-[1-8])\.jpg$/, '$1.webp')
}

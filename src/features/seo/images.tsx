function rendition(source: string, format:'avif'|'webp') {
  const local = /^\/images\/(hero(?:-[234])?|product-[1-8])\.jpg$/.exec(source)
  if (!local) return undefined
  const base = '/images/optimized/' + local[1]
  return `${base}-640.${format} 640w, ${base}-1280.${format} 1280w`
}

export function ResponsiveSources({ source, sizes }: { source:string; sizes:string }) {
  const avif = rendition(source,'avif')
  if (!avif) return null
  return <>
    <source type="image/avif" srcSet={avif} sizes={sizes}/>
    <source type="image/webp" srcSet={rendition(source,'webp')} sizes={sizes}/>
  </>
}

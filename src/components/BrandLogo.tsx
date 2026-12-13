type BrandLogoProps = {
  alt?: string
}

export function BrandLogo({ alt = 'Factory1800' }: BrandLogoProps) {
  return <picture>
    <source type="image/webp" srcSet="/images/optimized/factory1800-logo-480.webp 480w, /images/optimized/factory1800-logo-960.webp 960w"
      sizes="(max-width:760px) 180px, 260px"/>
    <img className="brand-logo" src="/images/factory1800-logo.png" alt={alt} width={2172} height={724}/>
  </picture>
}

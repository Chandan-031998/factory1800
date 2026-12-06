type BrandLogoProps = {
  alt?: string
}

export function BrandLogo({ alt = 'factory1800' }: BrandLogoProps) {
  return <img className="brand-logo" src="/images/factory1800-logo.png" alt={alt} />
}

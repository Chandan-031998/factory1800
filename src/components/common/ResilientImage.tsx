import { useState } from 'react'

type ResilientImageProps = Omit<React.ImgHTMLAttributes<HTMLImageElement>, 'src'> & {
  src?: string | null
  fallbackSrc: string
  containerClassName?: string
}

export function ResilientImage({ src, fallbackSrc, alt, className, containerClassName = '', onError, onLoad, ...props }: ResilientImageProps) {
  const preferred = src?.trim() || fallbackSrc
  return <ResilientImageInstance key={`${preferred}|${fallbackSrc}`} preferred={preferred} fallbackSrc={fallbackSrc} alt={alt} className={className} containerClassName={containerClassName} onError={onError} onLoad={onLoad} {...props} />
}

function ResilientImageInstance({ preferred, fallbackSrc, alt, className, containerClassName = '', onError, onLoad, ...props }: Omit<ResilientImageProps, 'src'> & { preferred: string }) {
  const [activeSrc, setActiveSrc] = useState(preferred)
  const [loaded, setLoaded] = useState(false)
  const [unavailable, setUnavailable] = useState(false)

  return <span className={`resilient-image ${loaded ? 'is-loaded' : ''} ${unavailable ? 'is-unavailable' : ''} ${containerClassName}`.trim()}>
    {!unavailable && <img
      {...props}
      className={className}
      src={activeSrc}
      alt={alt}
      onLoad={(event) => { setLoaded(true); onLoad?.(event) }}
      onError={(event) => {
        onError?.(event)
        if (activeSrc !== fallbackSrc) {
          setLoaded(false)
          setActiveSrc(fallbackSrc)
          return
        }
        setUnavailable(true)
      }}
    />}
  </span>
}

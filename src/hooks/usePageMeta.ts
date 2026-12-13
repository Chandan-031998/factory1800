import { useEffect } from 'react'
import { useLocation } from 'react-router-dom'
import { useBusiness } from '../features/business/settings'
import { cleanPath, headFields, makeMetadata, makeSchema, pathMeta, safeImage, type SchemaDetails } from '../features/seo/metadata.mjs'
import { useSeoSettings } from '../features/seo/settings'

type PageMetaOptions = SchemaDetails & { noindex?:boolean; ready?:boolean; exactTitle?:string; image?:string; type?:string }

function upsertMeta(key:string,value:string|undefined) {
  const attribute = key.startsWith('og:') ? 'property' : 'name'
  const existing = document.head.querySelector<HTMLMetaElement>(`meta[${attribute}="${key}"]`)
  if (value === undefined) { existing?.remove(); return }
  const node = existing ?? document.createElement('meta')
  node.setAttribute(attribute,key)
  node.content = value
  if (!existing) document.head.append(node)
}

export function usePageMeta(title:string,description:string,options:PageMetaOptions={}) {
  const { pathname } = useLocation()
  const { identity } = useBusiness()
  const settings = useSeoSettings()
  const defaults = pathMeta(cleanPath(pathname))
  const meta = makeMetadata(pathname,{
    heading:title, title:options.exactTitle || defaults?.[1],
    description:defaults?.[2] ?? description, noindex:options.noindex, image:options.image, type:options.type,
  },identity,settings.data?.settings)
  const schema = makeSchema(meta,options)
  const serialized = JSON.stringify({ title:meta.title, canonical:meta.canonical, fields:headFields(meta), schema })
  const favicon = settings.data?.settings.favicon
  const ready = options.ready !== false

  useEffect(() => {
    if (!ready) return
    const current = JSON.parse(serialized) as { title:string; canonical:string; fields:Record<string,string>; schema:unknown }
    document.title = current.title
    Object.entries(current.fields).forEach(([key,value]) => upsertMeta(key,value))
    for (const key of ['og:image:width','og:image:height']) if (!(key in current.fields)) upsertMeta(key,undefined)
    let link = document.head.querySelector<HTMLLinkElement>('link[rel="canonical"]')
    if (!link) { link = document.createElement('link'); link.rel='canonical'; document.head.append(link) }
    link.href = current.canonical
    document.querySelectorAll('script[data-fact18-schema]').forEach(node => node.remove())
    if (current.schema) {
      const script = document.createElement('script')
      script.type = 'application/ld+json'
      script.dataset.fact18Schema = 'true'
      script.text = JSON.stringify(current.schema)
      document.head.append(script)
    }
    if (favicon && safeImage(favicon).endsWith('.png')) {
      const icon = document.head.querySelector<HTMLLinkElement>('link[data-site-icon]')
      if (icon) { icon.href=safeImage(favicon); icon.removeAttribute('sizes') }
    }
    document.getElementById('prerendered-storefront')?.remove()
  },[serialized,ready,favicon])
  useEffect(() => { window.scrollTo({top:0,behavior:'instant'}) },[pathname])
}

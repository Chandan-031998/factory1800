export function studioReturnPath(value: string | null) {
  if (!value || value.length > 512 || !/^\/custom-studio\/(request|customise|create-design)(\?|$)/.test(value)) return null
  const target = new URL(value, 'https://factory1800.invalid')
  const search = new URLSearchParams()
  for (const key of ['category', 'product', 'variant', 'draft']) {
    const entry = target.searchParams.get(key)
    if (entry && /^[a-z0-9-]{1,160}$/i.test(entry)) search.set(key, entry)
  }
  return target.pathname + (search.size ? `?${search}` : '')
}

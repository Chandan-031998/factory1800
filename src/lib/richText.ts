const ALLOWED_TAGS = new Set(['P', 'BR', 'STRONG', 'B', 'EM', 'I', 'UL', 'OL', 'LI', 'A'])

export function sanitizeRichText(value: string) {
  const parsed = new DOMParser().parseFromString(value, 'text/html')
  parsed.body.querySelectorAll('*').forEach((element) => {
    if (!ALLOWED_TAGS.has(element.tagName)) {
      element.replaceWith(...Array.from(element.childNodes))
      return
    }
    Array.from(element.attributes).forEach((attribute) => {
      if (element.tagName !== 'A' || attribute.name !== 'href') element.removeAttribute(attribute.name)
    })
    if (element.tagName === 'A' && !/^(https?:|mailto:|\/)/i.test(element.getAttribute('href') ?? '')) {
      element.removeAttribute('href')
    }
  })
  return parsed.body.innerHTML.trim()
}

export function richTextSummary(value: string, limit = 220) {
  const parsed = new DOMParser().parseFromString(sanitizeRichText(value), 'text/html')
  const text = (parsed.body.querySelector('p')?.textContent || parsed.body.textContent || '').replace(/\s+/g, ' ').trim()
  if (text.length <= limit) return text
  const shortened = text.slice(0, limit + 1).replace(/\s+\S*$/, '').trim()
  return `${shortened}…`
}

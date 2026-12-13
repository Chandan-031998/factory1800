export const defaultSupportMobile = '+91 63611 85043'

export function telephoneHref(number: string) {
  return 'tel:' + number.trim().replace(/[^\d+]/g, '')
}

export function whatsAppHref(number: string) {
  const international = number.trim().replace(/[\s()-]/g, '')
  return /^\+[1-9]\d{7,14}$/.test(international) ? 'https://wa.me/' + international.slice(1) : null
}

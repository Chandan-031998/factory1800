export const defaultSupportMobile = '+91 63611 85043'

export function telephoneHref(number: string) {
  return 'tel:' + number.trim().replace(/[^\d+]/g, '')
}

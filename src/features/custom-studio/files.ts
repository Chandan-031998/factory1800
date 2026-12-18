import { newRequestId } from '../../lib/requestId'
import type { ReferenceAttachment } from './draft'

const allowedTypes: Record<string, string> = {
  jpg: 'image/jpeg',
  jpeg: 'image/jpeg',
  png: 'image/png',
  webp: 'image/webp',
  pdf: 'application/pdf',
}
export const referenceFileAccept = '.jpg,.jpeg,.png,.webp,.pdf'
export const referenceFileLimit = 10 * 1024 * 1024

export function referenceFileType(file: File) {
  const extension = file.name.match(/\.([a-z]+)$/i)?.[1].toLowerCase() ?? ''
  const mime = Object.hasOwn(allowedTypes, extension) ? allowedTypes[extension] : undefined
  return mime && (!file.type || file.type === mime) ? mime : undefined
}

export type ReferencePolicy = {max_bytes:number;allowed_types:string[]}

export function collectReferenceFiles(existing: ReferenceAttachment[], files: File[], maxFiles: number, fieldKey?: string, policy?: ReferencePolicy) {
  const attachments = [...existing]
  const errors: string[] = []
  const limit = policy?.max_bytes ?? referenceFileLimit
  for (const file of files) {
    const type = referenceFileType(file)
    if (!type || (policy && !policy.allowed_types.includes(type))) errors.push(`${file.name} isn’t a supported file type.`)
    else if (!file.size || file.size > limit) errors.push(`${file.name} must be between 1 byte and ${limit/1024/1024} MB.`)
    else if (file.name.length > 255 || Array.from(file.name).some((character) => character.charCodeAt(0) < 32 || character.charCodeAt(0) === 127)) errors.push('Use a filename of up to 255 characters without control characters.')
    else if (attachments.some(({ fieldKey: key, file: added }) =>
      key === fieldKey && added.name === file.name && added.size === file.size && added.lastModified === file.lastModified)) {
      errors.push(`${file.name} is already attached.`)
    } else if (attachments.length >= maxFiles) errors.push(`${file.name} exceeds the ${maxFiles}-file limit.`)
    else attachments.push({ id: newRequestId(), fieldKey, file, isImage: type.startsWith('image/') })
  }
  return { attachments, errors }
}

export async function hasReferenceSignature(file: File, mime: string) {
  const bytes = new Uint8Array(await file.slice(0, 12).arrayBuffer())
  const text = new TextDecoder('ascii').decode(bytes)
  if (mime === 'image/jpeg') return bytes[0] === 255 && bytes[1] === 216 && bytes[2] === 255
  if (mime === 'image/png') return [137, 80, 78, 71, 13, 10, 26, 10].every((value, index) => bytes[index] === value)
  if (mime === 'image/webp') return text.startsWith('RIFF') && text.slice(8) === 'WEBP'
  return text.startsWith('%PDF-')
}


import { useRef, useState } from 'react'
import { support, type SupportConfig } from '../../../services/vendorSupport'
import { invoiceOperationId } from './invoiceAmounts'

const extensions: Record<string,string> = { 'image/jpeg':'jpg', 'image/png':'png', 'image/webp':'webp', 'application/pdf':'pdf' }

export function supportFileError(files: File[], config: SupportConfig) {
  if (files.length > config.attachment_max_count) return `Attach up to ${config.attachment_max_count} files.`
  for (const file of files) {
    if (!config.attachment_mime_types.includes(file.type) || !extensions[file.type]) return `${file.name} must be a JPEG, PNG, WebP or PDF.`
    if (file.size < 1 || file.size > config.attachment_max_bytes) return `${file.name} exceeds the limit or is empty. Maximum 5 MiB per file.`
    if (!file.name.trim() || file.name.length > 180 || /[\p{Cc}/\\]/u.test(file.name)) return 'Choose filenames of up to 180 characters without path separators.'
  }
  return ''
}

type Submit = {
  target: string | null; supplier: string; operation: string; revision: number
  fields: Record<string,string>; files: File[]; config: SupportConfig
}

export function useSupportUpload() {
  const [progress,setProgress] = useState('')
  const pending = useRef<{ key: string; input: string; files: File[]; uploaded: Awaited<ReturnType<typeof support.upload>>[] } | null>(null)

  async function send({target,supplier,operation,revision,fields,files,config}: Submit) {
    const error = supportFileError(files,config)
    if (error) throw new Error(error)
    const input = JSON.stringify([target,supplier,operation,revision,fields])
    if (pending.current?.input !== input || pending.current.files.length !== files.length
      || pending.current.files.some((file,index) => file !== files[index])) {
      pending.current = { key:invoiceOperationId(),input,files,uploaded:[] }
    }
    const attempt = pending.current
    try {
      for (let index = attempt.uploaded.length; index < files.length; index += 1) {
        setProgress(`Uploading ${index + 1} of ${files.length} · ${files[index].name}`)
        const file = files[index]
        attempt.uploaded.push(await support.upload(supplier,target ?? attempt.key,invoiceOperationId(),extensions[file.type],file))
      }
      setProgress('Submitting to support…')
      const result = await support.command(target,supplier,operation,revision,attempt.key,{...fields,attachments:attempt.uploaded})
      pending.current = null
      return result
    } finally {
      setProgress('')
    }
  }

  return { send, progress }
}

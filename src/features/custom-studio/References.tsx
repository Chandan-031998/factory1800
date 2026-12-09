import { useEffect, useRef, useState } from 'react'
import { FileText, Upload, X } from 'lucide-react'
import { StudioFileInput } from './Fields'
import type { ReferenceAttachment } from './draft'

const allowedTypes: Record<string, string> = {
  jpg: 'image/jpeg',
  jpeg: 'image/jpeg',
  png: 'image/png',
  webp: 'image/webp',
  pdf: 'application/pdf',
}
const maxFiles = 10
const maxSize = 10 * 1024 * 1024
const acceptedFiles = '.jpg,.jpeg,.png,.webp,.pdf'

export function ReferenceUploader({ attachments, description, onChange, onDescription }: {
  attachments: ReferenceAttachment[]
  description: string
  onChange: (attachments: ReferenceAttachment[]) => void
  onDescription: (description: string) => void
}) {
  const [errors, setErrors] = useState<string[]>([])
  const [dragging, setDragging] = useState(false)
  const dragDepth = useRef(0)

  function addFiles(files: File[]) {
    const next = [...attachments]
    const issues: string[] = []
    for (const file of files) {
      const extension = file.name.match(/\.([a-z]+)$/i)?.[1].toLowerCase() ?? ''
      const type = Object.hasOwn(allowedTypes, extension) ? allowedTypes[extension] : undefined
      if (!type || (file.type && file.type !== type)) issues.push(`${file.name} isn’t a supported file type.`)
      else if (!file.size || file.size > maxSize) issues.push(`${file.name} must be between 1 byte and 10 MB.`)
      else if (next.some(({ file: existing }) => existing.name === file.name && existing.size === file.size && existing.lastModified === file.lastModified)) issues.push(`${file.name} is already attached.`)
      else if (next.length >= maxFiles) issues.push(`${file.name} exceeds the ${maxFiles}-file limit.`)
      else next.push({ id: JSON.stringify([file.name, file.size, file.lastModified]), file, isImage: type.startsWith('image/') })
    }
    setErrors(issues)
    onChange(next)
  }

  return <div className="studio-reference">
    <div className={`studio-drop ${dragging ? 'is-dragging' : ''}`}
      onDragEnter={(event) => {
        if (!event.dataTransfer.types.includes('Files')) return
        event.preventDefault()
        dragDepth.current += 1
        setDragging(true)
      }}
      onDragOver={(event) => {
        if (event.dataTransfer.types.includes('Files')) event.preventDefault()
      }}
      onDragLeave={() => {
        dragDepth.current = Math.max(0, dragDepth.current - 1)
        if (!dragDepth.current) setDragging(false)
      }}
      onDrop={(event) => {
        event.preventDefault()
        dragDepth.current = 0
        setDragging(false)
        addFiles(Array.from(event.dataTransfer.files))
      }}>
      <Upload size={24} aria-hidden="true" />
      <p>Drag and drop your references</p>
      <StudioFileInput id="studio-files" label="Choose files" describedBy="studio-file-hint" accept={acceptedFiles} multiple onFiles={addFiles} />
      <small id="studio-file-hint">JPG, JPEG, PNG, WebP or PDF. Up to {maxFiles} files, 10 MB each.</small>
    </div>
    <div className="studio-field__error" role="alert">
      {!!errors.length && <ul>{errors.map((error, index) => <li key={`${error}-${index}`}>{error}</li>)}</ul>}
    </div>
    <p className="studio-reference__status" role="status">{attachments.length ? `${attachments.length} of ${maxFiles} files added` : 'No references added. This step is optional.'}</p>
    <AttachmentList attachments={attachments} onRemove={(id) => {
      setErrors([])
      onChange(attachments.filter((attachment) => attachment.id !== id))
    }} />
    <div className="studio-field">
      <label className="studio-label" htmlFor="studio-reference-description">Reference descriptions</label>
      <textarea id="studio-reference-description" rows={3} maxLength={2000} value={description} onChange={(event) => onDescription(event.target.value)}
        placeholder="Note the file name and the details you’d like to use." />
      <small>References stay on this page while you work through the steps.</small>
    </div>
  </div>
}

function ImagePreview({ file }: { file: File }) {
  const image = useRef<HTMLImageElement>(null)
  useEffect(() => {
    const url = URL.createObjectURL(file)
    const element = image.current
    element?.setAttribute('src', url)
    return () => URL.revokeObjectURL(url)
  }, [file])
  return <img ref={image} alt="" />
}

export function AttachmentList({ attachments, onRemove }: {
  attachments: ReferenceAttachment[]
  onRemove?: (id: string) => void
}) {
  return attachments.length > 0 && <ul className="studio-attachments" aria-label="Reference attachments">
    {attachments.map(({ id, file, isImage }) => <li key={id}>
      <div className="studio-attachment__preview">{isImage ? <ImagePreview file={file} /> : <FileText size={24} aria-hidden="true" />}</div>
      <span><strong>{file.name}</strong><small>{Math.max(1, Math.round(file.size / 1024))} KB</small></span>
      {onRemove && <button type="button" className="icon-button" aria-label={`Remove ${file.name}`} onClick={() => onRemove(id)}><X /></button>}
    </li>)}
  </ul>
}

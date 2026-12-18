import { useEffect, useRef, useState } from 'react'
import { useMutation, useQuery } from '@tanstack/react-query'
import { useAuth } from '../../../context/AuthContext'
import { datasetKey, previewFreshTime, vendorDatasets, type DatasetDetail, type DatasetMedia } from '../../../services/vendorDatasets'
import { downloadArchive, downloadOriginal, exportDataset, safeFilename, saveFile } from './datasetDownloads'
import { VendorDialog, VendorEmpty } from './shared'
import { useDatasetPreviews } from './useDatasetPreviews'

const unavailableReasons = {
  invalid_path: 'The stored path does not match the vendor ownership rule.',
  bucket_unconfigured: 'No authorized private media bucket is configured.',
  private_object_unavailable: 'The linked object is missing or does not qualify for private review.',
}

function useMediaSource<T extends HTMLImageElement | HTMLVideoElement>(file?: Blob) {
  const element = useRef<T>(null)
  useEffect(() => {
    if (!file || !element.current) return
    const url = URL.createObjectURL(file)
    element.current.src = url
    return () => URL.revokeObjectURL(url)
  }, [file])
  return element
}

export function MediaThumbnail({ file, label, message }: { file?: Blob; label: string; message: string }) {
  const [broken, setBroken] = useState(false)
  const element = useMediaSource<HTMLImageElement>(file)
  return file && !broken ? <img ref={element} className="admin-dataset-thumb" alt={label} loading="lazy"
    referrerPolicy="no-referrer" onError={() => setBroken(true)} /> :
    <span className="admin-dataset-media-state">{broken ? 'Preview unavailable' : message}</span>
}

function PreviewContent({ item, file }: { item: DatasetMedia; file: Blob }) {
  const [broken, setBroken] = useState(false)
  const video = useMediaSource<HTMLVideoElement>(file)
  const image = useMediaSource<HTMLImageElement>(file)
  if (broken) return <p role="alert">Preview failed. Refresh to try again.</p>
  return item.type?.startsWith('video/')
    ? <video ref={video} className="admin-vendor-video" controls preload="metadata" onError={() => setBroken(true)} />
    : <img ref={image} alt={item.filename ?? item.label} referrerPolicy="no-referrer" onError={() => setBroken(true)} />
}

function OriginalPreview({ item, close }: { item: DatasetMedia; close: () => void }) {
  const { user } = useAuth()
  const preview = useQuery({
    queryKey: [...datasetKey, 'original-preview', user?.id, item.id],
    queryFn: () => vendorDatasets.original(item.id),
    staleTime: previewFreshTime, gcTime: previewFreshTime, retry: false,
  })
  const download = useMutation({ mutationFn: () => downloadOriginal(item) })
  return <VendorDialog title={item.filename ?? item.label} close={close} wide fullScreen busy={download.isPending}>
    <div className="admin-vendor-actions">
      <button className="admin-button primary" type="button" onClick={() => download.mutate()} disabled={download.isPending}>
        {download.isPending ? 'Downloading…' : 'Download original'}
      </button>
      <button className="admin-button" type="button" onClick={() => void preview.refetch()} disabled={preview.isFetching}>Refresh preview</button>
      <button className="admin-button" type="button" onClick={close}>Close</button>
    </div>
    {(preview.error || download.error) && <p role="alert" className="admin-error">{download.error?.message ?? 'Preview failed. Refresh to try again.'}</p>}
    {preview.isPending && <p role="status">Preparing private preview…</p>}
    {preview.data && <PreviewContent key={preview.dataUpdatedAt} file={preview.data} item={item} />}
  </VendorDialog>
}

function metadata(item: DatasetMedia) {
  const parts: string[] = []
  if (item.type) parts.push(item.type)
  if (Number(item.width) > 0 && Number(item.height) > 0) parts.push(`${item.width} × ${item.height} px`)
  if (item.size !== null && Number.isFinite(Number(item.size)) && Number(item.size) >= 0) {
    parts.push(Number(item.size) >= 1024 ? `${(Number(item.size) / 1024).toLocaleString('en-IN', { maximumFractionDigits: 1 })} KiB` : `${item.size} B`)
  }
  return parts.join(' · ')
}

export function DatasetGallery({ detail, gallery, emptyMessage }: { detail: DatasetDetail; gallery: DatasetMedia[]; emptyMessage: string }) {
  const [selected, setSelected] = useState<DatasetMedia | null>(null)
  const [limit, setLimit] = useState(16)
  const shown = gallery.slice(0, limit)
  const available = gallery.filter(item => item.available)
  const [previewElement, setPreviewElement] = useState<HTMLDivElement | null>(null)
  const thumbnails = useDatasetPreviews(shown.filter(item => item.available && item.type?.startsWith('image/')).slice(0, 100).map(item => item.id), previewElement)
  const archive = useMutation({ mutationFn: () => downloadArchive(detail, gallery) })
  const sku = safeFilename(String(detail.product.sku ?? ''), detail.product.id)

  return <section className="admin-panel admin-vendor-panel">
    <header><h2>Original media</h2></header>
    <div className="admin-vendor-actions">
      <button type="button" className="admin-button primary" disabled={!available.length || archive.isPending}
        onClick={() => archive.mutate()}>{archive.isPending ? 'Preparing ZIP…' : `Download all authorized media (ZIP)`}</button>
      <button type="button" className="admin-button" onClick={() =>
        saveFile(new Blob([JSON.stringify(exportDataset(detail, gallery), null, 2)], { type: 'application/json' }), `${sku}-dataset.json`)
      }>Export dataset JSON</button>
    </div>
    {archive.error && <p className="admin-error" role="alert">{archive.error.message}</p>}
    {available.length !== gallery.length && <p className="admin-notice">
      {available.length} of {gallery.length} linked files are authorized and available for download.
    </p>}
    {!gallery.length && <VendorEmpty>{emptyMessage}</VendorEmpty>}
    <div className="admin-dataset-gallery" ref={setPreviewElement}>
      {shown.map(item => {
        const file = thumbnails.data?.[item.id]
        return <article className="admin-dataset-media-card" key={item.id}>
          {item.available ? <button type="button" className="admin-dataset-preview-tile" onClick={() => setSelected(item)}
            aria-label={`Preview ${item.filename ?? item.label}`}>
            {item.type?.startsWith('video/') ? <span>Play original video</span> :
              <MediaThumbnail key={thumbnails.dataUpdatedAt} file={file} label={item.label}
                message={thumbnails.isFetching ? 'Preparing preview…' : 'Open original preview'} />}
          </button> : <p>{unavailableReasons[item.unavailable_reason ?? 'private_object_unavailable']}</p>}
          <strong>{item.filename ?? item.label}</strong>
          <span>{metadata(item)}</span>
          {item.primary && <span>Primary file</span>}
        </article>
      })}
    </div>
    {gallery.length > limit && <button type="button" className="admin-button" onClick={() => setLimit(limit + 16)}>Show more originals</button>}
    {selected && <OriginalPreview item={selected} close={() => setSelected(null)} />}
  </section>
}

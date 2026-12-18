import { vendorDatasets, type DatasetDetail, type DatasetMedia } from '../../../services/vendorDatasets'

export const archiveByteLimit = 100 * 1024 * 1024
export const archiveFileLimit = 100

export function safeFilename(name: string | null, fallback: string) {
  const clean = name?.normalize('NFC').replace(/[<>:"/\\|?*\p{Cc}\p{Cf}]/gu, '_')
    .trim().replace(/^\.+|[. ]+$/g, '').slice(0, 180)
  if (!clean) return fallback
  return /^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)/i.test(clean) ? `_${clean}` : clean
}

export function saveFile(blob: Blob, name: string) {
  const url = URL.createObjectURL(blob)
  const link = document.createElement('a')
  link.href = url
  link.download = name
  document.body.appendChild(link)
  link.click()
  link.remove()
  window.setTimeout(() => URL.revokeObjectURL(url), 30_000)
}

export function exportDataset(detail: DatasetDetail, media: DatasetMedia[]) {
  return { ...detail, media }
}

export async function downloadOriginal(item: DatasetMedia) {
  const [location] = await vendorDatasets.locations([item.id])
  if (!location) throw new Error('The original file is unavailable or access has changed.')
  const blob = await vendorDatasets.original(location)
  saveFile(blob, safeFilename(item.filename, item.id))
}

export async function downloadArchive(detail: DatasetDetail, gallery: DatasetMedia[], imagesOnly = false) {
  const available = gallery.filter(item => item.available && (!imagesOnly || item.type?.startsWith('image/')))
  if (!available.length) throw new Error('There are no authorized originals to download.')
  if (available.length > archiveFileLimit || available.reduce((bytes, item) => bytes + (Number(item.size) || 0), 0) > archiveByteLimit) {
    throw new Error('This dataset exceeds the ZIP limit of 100 files or 100 MiB. Download originals individually.')
  }
  const locations = new Map((await vendorDatasets.locations(available.map(item => item.id))).map(location => [location.id, location]))
  if (locations.size !== available.length) throw new Error('Availability changed. Refresh the dataset before creating the ZIP.')
  const { zipSync, strToU8 } = await import('fflate')
  const files: Record<string, Uint8Array> = Object.create(null)
  const mediaFiles: { id: string; entry: string }[] = []
  let bytes = 0
  for (const [index, item] of available.entries()) {
    const location = locations.get(item.id)
    if (!location) throw new Error('An original is unavailable. Refresh the dataset before creating the ZIP.')
    const blob = await vendorDatasets.original(location)
    bytes += blob.size
    if (bytes > archiveByteLimit) throw new Error('The ZIP exceeds 100 MiB. Download originals individually.')
    const entry = `originals/${index + 1}-${safeFilename(item.filename, item.id)}`
    files[entry] = new Uint8Array(await blob.arrayBuffer())
    mediaFiles.push({ id: item.id, entry })
  }
  files['dataset.json'] = strToU8(JSON.stringify({ ...exportDataset(detail, gallery), mediaFiles }, null, 2))
  // Store original bytes without recompression.
  const zip = zipSync(files, { level: 0 })
  saveFile(new Blob([new Uint8Array(zip)], { type: 'application/zip' }), `${safeFilename(String(detail.product.sku), detail.product.id)}-dataset.zip`)
}

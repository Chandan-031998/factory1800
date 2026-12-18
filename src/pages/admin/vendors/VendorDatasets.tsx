import { useEffect, useState } from 'react'
import { useMutation, useQuery } from '@tanstack/react-query'
import { Link, useSearchParams } from 'react-router-dom'
import { canRequestCorrections, datasetKey, mediaStateText, vendorDatasets, type DatasetRow } from '../../../services/vendorDatasets'
import { downloadArchive } from './datasetDownloads'
import { MediaThumbnail } from './DatasetMedia'
import { useDatasetPreviews } from './useDatasetPreviews'
import { ProductReviewDialog } from './ProductModeration'
import { vendorDate, vendorMoney } from './format'
import { VendorEmpty, VendorHeading, VendorLoading, VendorPager, VendorRefresh, VendorStatusBadge } from './shared'

const statuses = ['draft', 'submitted', 'under_review', 'corrections_requested', 'approved', 'rejected', 'inactive', 'archived']
const stockFilters = [{ id: 'available', name: 'In stock' }, { id: 'low', name: 'Low stock' }, { id: 'out', name: 'Out of stock' }]
const mediaFilters = [{ id: 'available', name: 'Has authorized images' }, { id: 'missing', name: 'Missing authorized images' }]
const columns = ['Image', 'Product', 'Vendor', 'Category', 'Unit supply price', 'Availability', 'Original images', 'Review status', 'Updated', 'Actions']

function DatasetResults({ rows, grid, inventory }: { rows: DatasetRow[]; grid: boolean; inventory: boolean }) {
  const [correction, setCorrection] = useState<DatasetRow | null>(null)
  const [previewElement, setPreviewElement] = useState<HTMLDivElement | null>(null)
  const thumbnails = useDatasetPreviews(rows.flatMap(row => row.media.thumbnail_id ?? []), previewElement)
  const archive = useMutation({
    mutationFn: async (row: DatasetRow) => {
      const [detail, gallery] = await Promise.all([vendorDatasets.detail(row.id), vendorDatasets.gallery(row.id)])
      await downloadArchive(detail, gallery, true)
    },
  })
  function cells(row: DatasetRow) {
    const file = thumbnails.data?.[row.media.thumbnail_id ?? '']
    const path = `/admin/vendors/products/${row.id}`
    return [
      <MediaThumbnail key={thumbnails.dataUpdatedAt} file={file} label={`${row.name} original`}
        message={row.media.thumbnail_id && thumbnails.isFetching ? 'Preparing preview…' : mediaStateText[row.media.state]} />,
      <><Link to={path} className="admin-vendor-table-link">{row.name}</Link><small>SKU {row.sku || '—'}</small></>,
      <Link to={`/admin/vendors/${row.vendor_id}`} className="admin-vendor-table-link">{row.store_name}</Link>,
      [row.category_name, row.subcategory_name].filter(Boolean).join(' / ') || '—',
      row.vendor_price !== null ? vendorMoney(row.vendor_price, 'INR') : '—',
      <>{row.available_quantity} available{row.variants.total > 0 && <small>
        {row.variants.in_stock}/{row.variants.total} variants in stock · {row.variants.available_units} units</small>}</>,
      <>{row.media.available_images} available / {row.media.image_count} linked
        {row.media.linked_count > row.media.available_count && <small>{row.media.linked_count - row.media.available_count} linked media unavailable</small>}</>,
      <><VendorStatusBadge status={row.corrections_requested ? 'corrections_requested' : row.approval_status} />{row.submitted_at && <small>Submitted {vendorDate(row.submitted_at)}</small>}</>,
      vendorDate(row.updated_at),
      <div className="admin-dataset-row-actions">
        <Link to={path} className="admin-button">{inventory ? 'View details' : 'View dataset'}</Link>
        <button type="button" className="admin-button" disabled={!row.media.available_images || archive.isPending}
          onClick={() => archive.mutate(row)}>{archive.isPending && archive.variables?.id === row.id ? 'Preparing ZIP…' : 'Download images'}</button>
        {canRequestCorrections(row.approval_status) && <>
          <Link to={`${path}#dataset-review`} className="admin-button">Review submission</Link>
          <button type="button" className="admin-button" onClick={() => setCorrection(row)}>Request corrections</button>
        </>}
      </div>,
    ]
  }
  return <>
    {archive.error && <p className="admin-error" role="alert">{archive.error.message}</p>}
    {thumbnails.error && <p className="admin-error" role="alert">{thumbnails.error.message}</p>}
    <div ref={setPreviewElement} className={grid ? 'admin-dataset-grid' : 'admin-table-wrap admin-dataset-table'}>
      {grid ? rows.map(row => <article key={row.id} className="admin-panel admin-dataset-card">
        {cells(row).map((content, index) => <div key={columns[index]}>
          {index > 1 && index < 9 && <small>{columns[index]}</small>}{content}
        </div>)}
      </article>) : <table className="admin-table">
        <thead><tr>{columns.map(column => <th key={column} scope="col">{column}</th>)}</tr></thead>
        <tbody>{rows.map(row => <tr key={row.id}>{cells(row).map((content, index) =>
          <td key={columns[index]}>{content}</td>)}</tr>)}</tbody>
      </table>}
    </div>
    {correction && <ProductReviewDialog product={correction.id} updatedAt={correction.updated_at} action="corrections" close={() => setCorrection(null)} />}
  </>
}

export default function VendorDatasets({ inventory = false }: { inventory?: boolean }) {
  const [params, setParams] = useSearchParams()
  const q = (params.get('q') ?? '').slice(0, 120)
  const [search, setSearch] = useState(q)
  const requestedPage = Number(params.get('page'))
  const page = Number.isInteger(requestedPage) && requestedPage >= 1 && requestedPage <= 100000 ? requestedPage : 1
  const filters = {
    q, supplier: params.get('vendor'), category: params.get('category'), review_status: params.get('status'),
    stock: params.get('stock'), images: params.get('images'), page_number: page,
  }
  const [display, setDisplay] = useState<'auto' | 'grid' | 'table'>('auto')
  const [narrow, setNarrow] = useState(() => matchMedia('(max-width: 800px)').matches)
  useEffect(() => {
    const media = matchMedia('(max-width: 800px)')
    const updateView = (event: MediaQueryListEvent) => setNarrow(event.matches)
    media.addEventListener('change', updateView)
    return () => media.removeEventListener('change', updateView)
  }, [])
  const result = useQuery({
    queryKey: [...datasetKey, 'list', filters], queryFn: () => vendorDatasets.list(filters), retry: false,
  })
  const update = (key: string, value: string) => {
    const next = new URLSearchParams(params)
    if (value) next.set(key, value)
    else next.delete(key)
    if (key !== 'page') next.delete('page')
    setParams(next)
  }
  const selects = [
    ['vendor', 'Vendor', result.data?.vendors ?? []],
    ['category', 'Category', result.data?.categories ?? []],
    ['status', 'Review status', [{ id: 'pending_review', name: 'Submitted or under review' }, ...statuses.map(id => ({ id, name: id.replaceAll('_', ' ') }))]],
    ['stock', 'Stock availability', stockFilters],
    ['images', 'Original images', mediaFilters],
  ] as const
  return <>
    <VendorHeading title={inventory ? 'Vendor Inventory' : 'Vendor Products'}
      detail={inventory ? 'Availability reported on vendor submissions.' : 'Review vendor datasets for manual catalogue creation.'}>
      <div className="admin-vendor-actions">
        <Link className="admin-button" to="/admin/vendors/assignments">Assigned catalogue inventory</Link>
        <VendorRefresh refresh={() => void result.refetch()} fetching={result.isFetching} />
      </div>
    </VendorHeading>
    <div className="admin-dataset-filters">
      <form className="admin-vendor-actions" onSubmit={event => { event.preventDefault(); update('q', search.trim()) }}>
        <label className="admin-field">Search datasets<input value={search} maxLength={120}
          placeholder="Product, SKU, vendor or category" onChange={event => setSearch(event.target.value)} /></label>
        <button className="admin-button" type="submit">Search</button>
      </form>
      {selects.map(([key, label, options]) => <label className="admin-field" key={key}>{label}
        <select value={params.get(key) ?? ''} onChange={event => update(key, event.target.value)}>
          <option value="">All</option>
          {!options.some(item => item.id === params.get(key)) && params.has(key) &&
            <option value={params.get(key) ?? ''}>Current selection</option>}
          {options.map(item => <option key={item.id} value={item.id}>{item.name}</option>)}
        </select>
      </label>)}
      <label className="admin-field">View<select value={display} onChange={event => setDisplay(event.target.value as typeof display)}>
        <option value="auto">Automatic</option><option value="table">Table</option><option value="grid">Grid</option>
      </select></label>
    </div>
    {result.isPending && <VendorLoading />}
    {result.error && <p role="alert" className="admin-error">{result.error.message}</p>}
    {result.data && <>
      {result.data.rows.length ? <DatasetResults rows={result.data.rows} inventory={inventory} grid={display === 'grid' || (display === 'auto' && narrow)} />
        : <VendorEmpty>No vendor datasets match these filters.</VendorEmpty>}
      <VendorPager page={page} total={result.data.count} change={value => update('page', String(value))} />
    </>}
  </>
}

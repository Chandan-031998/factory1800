import { useEffect, useMemo, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useLocation } from 'react-router-dom'
import { ImagePlus, Pencil, Plus } from 'lucide-react'
import type { Database } from '../../types/database.types'
import { adminDataService } from '../../services/adminData'
import { storageService } from '../../services/storage'
import { ResilientImage } from '../../components/common/ResilientImage'
import { categoryFallback } from '../../lib/categoryImages'
import { VendorCategoryAttributes } from './vendors/VendorCategoryAttributes'

type CategoryRow = Database['public']['Tables']['categories']['Row']
type CategorySave = { id?: string; name: string; slug: string; description: string | null; parent_id: string | null; image_path: string | null; sort_order: number; is_active: boolean; vendor_required_documents?: string[]; vendor_expiring_documents?: string[]; imageFile?: File | null }
const toSlug = (value: string) => value.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '')

export default function AdminCatalog() {
  const location = useLocation()
  const subcategoriesOnly = location.pathname.endsWith('/subcategories')
  const [view, setView] = useState<'categories' | 'collections'>(location.pathname.endsWith('/collections') ? 'collections' : 'categories')
  const [formOpen, setFormOpen] = useState(false)
  const [editingCategory, setEditingCategory] = useState<CategoryRow | null>(null)
  const queryClient = useQueryClient()
  const categories = useQuery({ queryKey: ['admin', 'categories'], queryFn: adminDataService.categories })
  const collections = useQuery({ queryKey: ['admin', 'collections'], queryFn: adminDataService.collections })
  const closeForm = () => { setFormOpen(false); setEditingCategory(null) }
  const saveCategory = useMutation({
    mutationFn: async ({ imageFile, ...values }: CategorySave) => {
      const previousPath = editingCategory?.image_path ?? null
      const saved = await adminDataService.saveCategory(values)
      if (!saved) throw new Error('The category could not be saved.')
      if (!imageFile) {
        if (previousPath && !values.image_path) await storageService.removeCategoryImage(previousPath)
        return saved
      }
      let uploadedPath = ''
      try {
        uploadedPath = await storageService.uploadCategoryImage(saved.id, imageFile)
        const updated = await adminDataService.saveCategory({ ...values, id: saved.id, image_path: uploadedPath })
        if (previousPath && previousPath !== uploadedPath) await storageService.removeCategoryImage(previousPath)
        return updated
      } catch (error) {
        if (uploadedPath) await storageService.removeCategoryImage(uploadedPath).catch(() => undefined)
        throw error
      }
    },
    onSuccess: () => {
      closeForm()
      void queryClient.invalidateQueries({ queryKey: ['admin', 'categories'] })
      void queryClient.invalidateQueries({ queryKey: ['categories'] })
    },
  })
  const saveCollection = useMutation({ mutationFn: adminDataService.saveCollection, onSuccess: () => { closeForm(); void queryClient.invalidateQueries({ queryKey: ['admin', 'collections'] }) } })
  const openCreate = () => { setEditingCategory(null); setFormOpen(true) }
  const openEdit = (category: CategoryRow) => { setEditingCategory(category); setFormOpen(true) }

  return <>
    <header className="admin-page-header"><div><h1>{subcategoriesOnly?'Subcategories':view==='collections'?'Collections':'Categories'}</h1><p>Organise catalogue navigation, imagery and published storefront groupings without source changes.</p></div><button className="admin-button primary" onClick={openCreate}><Plus />Create {subcategoriesOnly?'subcategory':view === 'categories' ? 'category' : 'collection'}</button></header>
    <div className="admin-toolbar"><button className={`admin-button ${view === 'categories' ? 'primary' : ''}`} onClick={() => { setView('categories'); closeForm() }}>Categories</button><button className={`admin-button ${view === 'collections' ? 'primary' : ''}`} onClick={() => { setView('collections'); closeForm() }}>Collections</button></div>
    {formOpen && (view === 'categories' ? <CategoryEditor category={editingCategory} categories={categories.data ?? []} pending={saveCategory.isPending} error={saveCategory.error} onCancel={closeForm} onSave={(values) => saveCategory.mutate(values)} /> : <CollectionEditor pending={saveCollection.isPending} error={saveCollection.error} onCancel={closeForm} onSave={(values) => saveCollection.mutate(values)} />)}
    {formOpen && view==='categories' && editingCategory?.vendor_required_documents && <VendorCategoryAttributes key={editingCategory.id} category={editingCategory.id} />}
    <div className="admin-table-wrap"><table className="admin-table"><thead><tr><th>{view === 'categories' ? 'Image' : 'Name'}</th>{view === 'categories' && <th>Name</th>}<th>Slug</th><th>{view === 'categories' ? 'Parent' : 'Status'}</th><th>{view === 'categories' ? 'Order' : 'Schedule'}</th><th>Actions</th></tr></thead><tbody>{view === 'categories' ? categories.data?.map((item) => <tr key={item.id}><td><span className="admin-category-thumb"><ResilientImage src={item.image_path ? storageService.publicUrl('category-images', item.image_path) : null} fallbackSrc={categoryFallback(item.slug)} alt="" /></span></td><td><strong>{item.name}</strong><small>{item.is_active ? 'Published' : 'Unpublished'}</small></td><td>{item.slug}</td><td>{categories.data.find((parent) => parent.id === item.parent_id)?.name ?? '—'}</td><td>{item.sort_order}</td><td><button className="admin-icon-button" onClick={() => openEdit(item)} aria-label={`Edit ${item.name}`}><Pencil /></button></td></tr>) : collections.data?.map((item) => <tr key={item.id}><td><strong>{String(item.name)}</strong></td><td>{String(item.slug)}</td><td><span className={`admin-status ${item.status}`}>{String(item.status)}</span></td><td>{item.starts_at ? new Date(String(item.starts_at)).toLocaleDateString('en-IN') : 'Always'}</td><td>—</td></tr>)}</tbody></table></div>
  </>
}

function CategoryEditor({ category, categories, pending, error, onCancel, onSave }: { category: CategoryRow | null; categories: CategoryRow[]; pending: boolean; error: Error | null; onCancel: () => void; onSave: (values: CategorySave) => void }) {
  const [imageFile, setImageFile] = useState<File | null>(null)
  const [removeImage, setRemoveImage] = useState(false)
  const previewUrl = useMemo(() => imageFile ? URL.createObjectURL(imageFile) : null, [imageFile])
  useEffect(() => () => { if (previewUrl) URL.revokeObjectURL(previewUrl) }, [previewUrl])
  const currentImage = previewUrl ?? (!removeImage && category?.image_path ? storageService.publicUrl('category-images', category.image_path) : null)
  return <section className="admin-panel admin-category-editor"><div className="admin-category-preview"><ResilientImage src={currentImage} fallbackSrc={categoryFallback(category?.slug ?? 'sarees')} alt={category ? `${category.name} category preview` : 'New category image preview'} /><span>{imageFile ? 'New image preview' : category?.image_path && !removeImage ? 'Current image' : 'Storefront fallback preview'}</span></div><form className="admin-form" onSubmit={(event) => { event.preventDefault(); const data = new FormData(event.currentTarget); const name = String(data.get('name')); const requiredDocuments = data.get('vendor-documents'); const expiringDocuments = data.get('vendor-expiring-documents'); onSave({ id: category?.id, name, slug: toSlug(String(data.get('slug') || name)), description: String(data.get('description') || '') || null, parent_id: String(data.get('parent') || '') || null, image_path: removeImage ? null : category?.image_path ?? null, sort_order: Number(data.get('sort') || 0), is_active: data.get('active') === 'on', ...(typeof requiredDocuments === 'string' ? { vendor_required_documents:[...new Set(requiredDocuments.split(',').map(type=>type.trim()).filter(Boolean))] } : {}), ...(typeof expiringDocuments === 'string' ? { vendor_expiring_documents:[...new Set(expiringDocuments.split(',').map(type=>type.trim()).filter(Boolean))] } : {}), imageFile }) }}>
    <label className="admin-field">Name<input name="name" required defaultValue={category?.name} /></label><label className="admin-field">Slug<input name="slug" defaultValue={category?.slug} placeholder="Generated from name if empty" /></label><label className="admin-field full">Description<textarea name="description" rows={3} defaultValue={category?.description ?? ''} /></label><label className="admin-field">Parent category<select name="parent" defaultValue={category?.parent_id ?? ''}><option value="">None</option>{categories.filter((item) => item.id !== category?.id).map((item) => <option value={item.id} key={item.id}>{item.name}</option>)}</select></label><label className="admin-field">Display order<input name="sort" type="number" min="0" defaultValue={category?.sort_order ?? categories.length + 1} /></label>
    {category?.vendor_required_documents && <label className="admin-field full">Required vendor document types<input name="vendor-documents" defaultValue={category.vendor_required_documents.join(', ')} maxLength={2500} /><small>Use comma-separated Seller Central document type keys.</small></label>}
    {category?.vendor_expiring_documents && <label className="admin-field full">Required documents with an expiry date
      <input name="vendor-expiring-documents" defaultValue={category.vendor_expiring_documents.join(', ')} maxLength={2500} />
      <small>Use comma-separated Seller Central document type keys. These documents are mandatory and require a recorded expiry date.</small>
    </label>}
    <label className="admin-field full admin-image-input"><span>Category image</span><span className="admin-dropzone"><ImagePlus /><input type="file" accept="image/jpeg,image/png,image/webp,image/avif" onChange={(event) => { setImageFile(event.target.files?.[0] ?? null); setRemoveImage(false) }} /><small>JPEG, PNG, WebP or AVIF. Maximum 10 MB.</small></span></label>
    {category?.image_path && <label className="admin-field full"><span><input type="checkbox" checked={removeImage} onChange={(event) => { setRemoveImage(event.target.checked); if (event.target.checked) setImageFile(null) }} /> Remove the stored image and use the safe storefront fallback</span></label>}<label className="admin-field"><span><input name="active" type="checkbox" defaultChecked={category?.is_active ?? true} /> Published on storefront</span></label>{error && <p className="admin-error full">{error.message}</p>}<div className="admin-actions full"><button className="admin-button primary" disabled={pending}>{pending ? 'Saving…' : 'Save category'}</button><button type="button" className="admin-button" onClick={onCancel}>Cancel</button></div>
  </form></section>
}

function CollectionEditor({ pending, error, onCancel, onSave }: { pending: boolean; error: Error | null; onCancel: () => void; onSave: (values: { name: string; slug: string; description: string | null; status: 'draft' | 'published' | 'archived' }) => void }) {
  return <section className="admin-panel" style={{ marginBottom: 18 }}><form className="admin-form" onSubmit={(event) => { event.preventDefault(); const data = new FormData(event.currentTarget); const name = String(data.get('name')); onSave({ name, slug: toSlug(String(data.get('slug') || name)), description: String(data.get('description') || '') || null, status: String(data.get('status')) as 'draft' | 'published' | 'archived' }) }}><label className="admin-field">Name<input name="name" required /></label><label className="admin-field">Slug<input name="slug" placeholder="Generated from name if empty" /></label><label className="admin-field full">Description<textarea name="description" rows={3} /></label><label className="admin-field">Status<select name="status"><option value="draft">Draft</option><option value="published">Published</option></select></label>{error && <p className="admin-error full">{error.message}</p>}<div className="admin-actions full"><button className="admin-button primary" disabled={pending}>{pending ? 'Saving…' : 'Save collection'}</button><button type="button" className="admin-button" onClick={onCancel}>Cancel</button></div></form></section>
}

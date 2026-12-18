import { newRequestId } from '../../../lib/requestId'
import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { commercialQuoteKey, commercialQuotes, type CommercialVersion } from '../../../services/commercialQuotes'
import { vendorAdmin } from '../../../services/vendorAdmin'
import type { Json } from '../../../types/database.types'
import { vendorDateInput } from './format'
import { CommercialQuoteDocument } from './CommercialQuoteDocument'
import { inrToPaise, paiseToInput, quotationTotal, supplyMoney } from './commercialQuoteMoney'
import { VendorDialog } from './shared'

type Item = {
  key: string
  kind: 'catalogue' | 'dataset'
  product_id: string
  variant_id: string | null
  price: string
  reference_quantity: number
  preparation_days: number
  customization: boolean
  notes: string
  name: string
  sku: string
  variant_name: string | null
}
const emptyLine = (): Item => ({ key: newRequestId(), kind: 'dataset', product_id: '', variant_id: null, price: '',
  reference_quantity: 1, preparation_days: 0, customization: false, notes: '', name: '', sku: '', variant_name: null })

export function CommercialQuoteEditor({ initial, vendor, vendorName, reference, close, busy, failure, submit }: {
  initial?: CommercialVersion
  vendor?: string
  vendorName?: string
  reference: string
  close?: () => void
  busy: boolean
  failure?: string
  submit: (supplier: string, action: string, body: Json) => void
}) {
  const today = vendorDateInput(new Date())
  const [supplier, setSupplier] = useState(vendor ?? '')
  const [vendorSearch, setVendorSearch] = useState('')
  const [productSearch, setProductSearch] = useState('')
  const [preview, setPreview] = useState<CommercialVersion | null>(null)
  const [error, setError] = useState('')
  const [header, setHeader] = useState({
    subject: initial?.subject ?? '', quote_date: initial?.quote_date ?? today,
    valid_until: initial && initial.valid_until >= today ? initial.valid_until : today,
    terms: initial?.terms ?? '', shared_notes: initial?.shared_notes ?? '', tax_terms: initial?.tax_terms ?? '',
    internal_note: initial?.internal_note ?? '',
  })
  const [lines, setLines] = useState<Item[]>(() => initial?.lines.map(item => ({
    key: item.id, kind: item.catalogue_id ? 'catalogue' : 'dataset', product_id: item.catalogue_id ?? item.submission_id ?? '',
    variant_id: item.variant_id, price: paiseToInput(item.unit_price_paise), reference_quantity: item.reference_quantity,
    preparation_days: item.preparation_days, customization: item.customization, notes: item.notes, name: item.snapshot_name,
    sku: item.sku, variant_name: item.variant_name,
  })) ?? [emptyLine()])
  const vendors = useQuery({
    queryKey: [...commercialQuoteKey, 'approved-vendors', vendorSearch],
    queryFn: () => vendorAdmin.list({ q: vendorSearch, wanted_status: 'approved', page_size: 50 }), enabled: !vendor, retry: false,
  })
  const products = useQuery({
    queryKey: [...commercialQuoteKey, 'products', supplier, productSearch],
    queryFn: () => commercialQuotes.products(supplier, productSearch), enabled: Boolean(supplier), retry: false,
  })

  function changeLine(key: string, next: Partial<Item>) {
    setLines(items => items.map(item => item.key === key ? { ...item, ...next } : item))
  }

  const values = lines.map(item => ({
    kind: item.kind, product_id: item.product_id, variant_id: item.variant_id, unit_price_paise: inrToPaise(item.price) ?? 0,
    reference_quantity: item.reference_quantity, preparation_days: item.preparation_days, customization: item.customization, notes: item.notes,
  }))
  const total = quotationTotal(values)
  function save(action: string) {
    if (!supplier || !header.subject.trim() || !header.quote_date || !header.valid_until ||
      values.some(item => !item.product_id || item.unit_price_paise <= 0 || !Number.isInteger(item.reference_quantity) ||
        item.reference_quantity < 1 || item.reference_quantity > 10000 || !Number.isInteger(item.preparation_days) ||
        item.preparation_days < 0 || item.preparation_days > 365)) {
      setError('Choose an approved supplier and enter a valid header, unit price, reference quantity and preparation time for every line.')
      return
    }
    setError('')
    if (action === 'preview') {
      setPreview({
        ...header, id: 'draft', author_party: 'admin', number: null, sent_at: null, base_version: null, total_paise: total,
        vendor_business: vendorName ?? vendors.data?.rows.find(row => row.id === supplier)?.store_name ?? '',
        lines: lines.map((item, index) => ({
          ...values[index], id: item.key, catalogue_id: item.kind === 'catalogue' ? item.product_id : null,
          submission_id: item.kind === 'dataset' ? item.product_id : null, snapshot_name: item.name, sku: item.sku,
          variant_name: item.variant_name, total_paise: values[index].unit_price_paise * item.reference_quantity,
        })),
      })
    } else submit(supplier, action, { ...header, lines: values })
  }

  return <><form className="admin-panel admin-form admin-commercial-form" onSubmit={event => {
    event.preventDefault()
    const button = (event.nativeEvent as SubmitEvent).submitter as HTMLButtonElement | null
    save(button?.value || 'save_draft')
  }}>
    {!vendor && <>
      <label className="admin-field">Find an approved vendor<input value={vendorSearch} maxLength={120} onChange={event => setVendorSearch(event.target.value)} /></label>
      <label className="admin-field">Approved vendor<select value={supplier} required onChange={event => { setSupplier(event.target.value); setLines([emptyLine()]) }}>
        <option value="">Select vendor</option>
        {supplier && !vendors.data?.rows.some(row => row.id === supplier) && <option value={supplier}>{supplier}</option>}
        {vendors.data?.rows.map(row => <option key={row.id} value={row.id}>{row.store_name}</option>)}
      </select></label>
    </>}
    <label className="admin-field full">Quotation subject<input required maxLength={160} value={header.subject} onChange={event => setHeader({ ...header, subject: event.target.value })}/></label>
    <label className="admin-field">Quotation date<input type="date" required max={today} value={header.quote_date} onChange={event => setHeader({ ...header, quote_date: event.target.value })}/></label>
    <label className="admin-field">Valid until<input type="date" required min={header.quote_date} value={header.valid_until} onChange={event => setHeader({ ...header, valid_until: event.target.value })}/></label>
    {([
      ['terms', 'Commercial terms', 4000], ['tax_terms', 'Price inclusion terms', 1000],
      ['shared_notes', 'Supplier-visible notes', 4000], ['internal_note', 'Internal Admin notes', 4000],
    ] as const).map(([key, label, length]) => <label className="admin-field full" key={key}>{label}
      <textarea maxLength={length} value={header[key]} onChange={event => setHeader({ ...header, [key]: event.target.value })}/></label>)}
    <label className="admin-field full">Find eligible products or datasets<input value={productSearch} maxLength={120} onChange={event => setProductSearch(event.target.value)} disabled={!supplier}/></label>
    {lines.map((item, index) => {
      const selected = products.data?.find(choice => choice.id === item.product_id && choice.kind === item.kind)
      return <fieldset className="admin-panel admin-form full admin-commercial-line" key={item.key}>
        <legend>Line {index + 1}</legend>
        <label className="admin-field full">Product or approved dataset<select required value={item.product_id ? `${item.kind}:${item.product_id}` : ''}
          onChange={event => {
            const choice = products.data?.find(option => `${option.kind}:${option.id}` === event.target.value)
            if (choice) changeLine(item.key, { kind: choice.kind, product_id: choice.id, name: choice.name, sku: choice.sku,
              variant_id: null, variant_name: null, price: choice.suggested_paise ? paiseToInput(choice.suggested_paise) : '' })
            else changeLine(item.key, { product_id: '', variant_id: null, sku: '', name: '' })
          }}>
          <option value="">Select product</option>
          {!selected && item.product_id && <option value={`${item.kind}:${item.product_id}`}>{item.name}</option>}
          {products.data?.map(choice => <option key={`${choice.kind}:${choice.id}`} value={`${choice.kind}:${choice.id}`}>
            {choice.name} · {choice.kind} {choice.sku && `· ${choice.sku}`}</option>)}
        </select></label>
        <label className="admin-field">Variant<select value={item.variant_id ?? ''} onChange={event => {
          const variant = selected?.variants.find(choice => choice.id === event.target.value)
          changeLine(item.key, { variant_id: variant?.id ?? null, variant_name: variant?.name ?? null, sku: variant?.sku ?? selected?.sku ?? item.sku })
        }}>
          <option value="">Product-wide terms</option>
          {item.variant_id && !selected?.variants.some(choice => choice.id === item.variant_id) &&
            <option value={item.variant_id}>{item.variant_name ?? item.sku}</option>}
          {selected?.variants.map(choice => <option key={choice.id} value={choice.id}>{choice.name} · {choice.sku}</option>)}
        </select></label>
        <label className="admin-field">Unit supply price (INR)<input required inputMode="decimal" maxLength={11} value={item.price} onChange={event => changeLine(item.key, { price: event.target.value })}/></label>
        <label className="admin-field">Reference quantity<input required type="number" min={1} max={10000} value={item.reference_quantity} onChange={event => changeLine(item.key, { reference_quantity: Number(event.target.value) })}/></label>
        <label className="admin-field">Preparation days<input required type="number" min={0} max={365} value={item.preparation_days} onChange={event => changeLine(item.key, { preparation_days: Number(event.target.value) })}/></label>
        <label className="admin-check full"><input type="checkbox" checked={item.customization} onChange={event => changeLine(item.key, { customization: event.target.checked })}/>Customization available</label>
        <label className="admin-field full">Line notes<textarea maxLength={2000} value={item.notes} onChange={event => changeLine(item.key, { notes: event.target.value })}/></label>
        <p>Indicative line value {supplyMoney(values[index].unit_price_paise * item.reference_quantity)}</p>
        {lines.length > 1 && <button type="button" className="admin-button" onClick={() => setLines(lines.filter(line => line.key !== item.key))}>Remove line {index + 1}</button>}
      </fieldset>
    })}
    <div className="admin-actions full"><button type="button" className="admin-button" disabled={lines.length >= 50} onClick={() => setLines([...lines, emptyLine()])}>Add line</button>
      <strong>Indicative quotation value {supplyMoney(total)}</strong></div>
    <p className="full">Reference quantities are for comparison and carry no purchase commitment.</p>
    {(error || failure || products.error || vendors.error) && <p className="admin-error full" role="alert">{error || failure || products.error?.message || vendors.error?.message}</p>}
    <div className="admin-actions full">
      {close && <button className="admin-button" type="button" onClick={close}>Cancel</button>}
      <button type="submit" value="preview" className="admin-button" disabled={busy}>Preview</button>
      <button type="submit" value="save_draft" className="admin-button" disabled={busy}>Save draft</button>
      <button type="submit" value="send" className="admin-button primary" disabled={busy}>Send quotation</button>
    </div>
  </form>{preview && <VendorDialog title="Quotation preview" wide close={() => setPreview(null)}>
    <CommercialQuoteDocument reference={reference} version={preview} accepted={false}/>
    <button type="button" className="admin-button" onClick={() => setPreview(null)}>Close preview</button>
  </VendorDialog>}</>
}

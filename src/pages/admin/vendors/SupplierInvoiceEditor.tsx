import { useRef, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { invoiceQueryKey, supplierInvoices, type InvoiceCandidate, type InvoiceDetail, type InvoiceDocument, type InvoiceVersion, type TaxMode } from '../../../services/supplierInvoices'
import { vendorDate, vendorDateInput } from './format'
import { invoiceAmountInput, invoiceMoney, invoiceOperationId, parseInvoiceAmount } from './invoiceAmounts'
import { VendorEmpty, VendorLoading, VendorPager, VendorTable } from './shared'

type EditableLine = InvoiceCandidate & { amount: string }

export default function SupplierInvoiceEditor({ invoice, seed }: { invoice: InvoiceDetail; seed: InvoiceVersion | undefined }) {
  const client = useQueryClient()
  const [items, setItems] = useState<EditableLine[]>(() => seed?.lines.map(line => ({ ...line, amount: invoiceAmountInput(line.reported_unit_paise) })) ?? [])
  const [document, setDocument] = useState<InvoiceDocument | null>(seed?.document ?? null)
  const [file, setFile] = useState<File | null>(null)
  const uploaded = useRef<{ file: File; path: string } | null>(null)
  const attempt = useRef<{ input: string; key: string } | null>(null)
  const [search, setSearch] = useState('')
  const [page, setPage] = useState(1)
  const [taxMode, setTaxMode] = useState<TaxMode>(seed?.tax_mode ?? 'none')
  const [tax, setTax] = useState(invoiceAmountInput(seed?.tax_paise ?? 0))
  const [adjustment, setAdjustment] = useState(invoiceAmountInput(seed?.adjustment_paise ?? 0))
  const [error, setError] = useState('')
  const [notice, setNotice] = useState('')
  const candidates = useQuery({
    queryKey: [...invoiceQueryKey, 'eligible', invoice.id, search, page],
    queryFn: () => supplierInvoices.candidates(invoice.vendor_id, invoice.id, search, page), retry: false,
  })
  const upload = useMutation({
    async mutationFn() {
      if (!file || file.type !== 'application/pdf' || file.size === 0 || file.size > 15 * 1024 * 1024 || !/\.pdf$/i.test(file.name)) {
        throw new Error('Choose an original PDF within 15 MiB.')
      }
      if (uploaded.current?.file !== file) {
        const path = await supplierInvoices.uploadOriginal(invoice.id, file, invoiceOperationId())
        uploaded.current = { file, path }
      }
      return supplierInvoices.registerOriginal(invoice.id, uploaded.current.path, file.name)
    },
    onSuccess: result => { setDocument(result); setNotice('Original PDF registered. Save the draft or submit to attach it to this version.') },
  })
  const save = useMutation({
    async mutationFn({ form, action }: { form: FormData; action: 'save' | 'submit' }) {
      const field = (name: string) => String(form.get(name) ?? '')
      const amounts = items.map(item => ({ item_id: item.item_id, quantity: item.quantity, reported_unit_paise: parseInvoiceAmount(item.amount) }))
      const supplierSubtotal = parseInvoiceAmount(field('subtotal_paise'))
      const reportedTax = taxMode === 'none' ? 0 : parseInvoiceAmount(tax)
      const recordedAdjustment = parseInvoiceAmount(adjustment)
      const supplierTotal = parseInvoiceAmount(field('total_paise'))
      if (reportedTax === null || reportedTax < 0 || recordedAdjustment === null ||
          amounts.some(item => item.reported_unit_paise === null || item.reported_unit_paise < 0) ||
          (field('subtotal_paise') && (supplierSubtotal === null || supplierSubtotal < 0)) ||
          (field('total_paise') && (supplierTotal === null || supplierTotal <= 0))) {
        throw new Error('Enter valid rupee amounts with up to two decimal places.')
      }
      if (action === 'submit' && (!document || !items.length || supplierSubtotal === null ||
          supplierTotal === null || BigInt(supplierSubtotal) !== lineSubtotal ||
          BigInt(supplierTotal) !== calculatedTotal || (taxMode === 'inclusive' && reportedTax > supplierSubtotal))) {
        throw new Error('Attach the original PDF and reconcile the selected lines, supplier subtotal, tax, adjustments and total.')
      }
      const body = {
        supplier_number: field('supplier_number'), invoice_date: field('invoice_date'), received_date: field('received_date'),
        supplier_business: field('supplier_business'), supplier_tax_id: field('supplier_tax_id'), currency: 'INR',
        subtotal_paise: supplierSubtotal, tax_paise: reportedTax, tax_mode: taxMode, adjustment_paise: recordedAdjustment,
        adjustment_reason: field('adjustment_reason'), total_paise: supplierTotal, shared_notes: field('shared_notes'),
        internal_note: field('internal_note'), document_id: document?.id ?? null, lines: amounts,
      }
      const input = JSON.stringify([action, body])
      if (attempt.current?.input !== input) attempt.current = { input, key: invoiceOperationId() }
      return supplierInvoices.command(invoice.id, invoice.vendor_id, action, invoice.revision, attempt.current.key, body)
    },
    onSuccess: async () => {
      await client.invalidateQueries({ queryKey: invoiceQueryKey })
    },
    onError: problem => setError(problem.message),
  })
  const lineSubtotal = items.reduce((total, line) => total + BigInt(parseInvoiceAmount(line.amount) ?? 0) * BigInt(line.quantity), 0n)
  const supplySubtotal = items.reduce((total, line) => total + BigInt(line.agreed_unit_paise) * BigInt(line.quantity), 0n)
  const calculatedTotal = lineSubtotal + BigInt(parseInvoiceAmount(adjustment) ?? 0) + BigInt(taxMode === 'exclusive' ? parseInvoiceAmount(tax) ?? 0 : 0)
  const today = vendorDateInput(new Date())
  const busy = upload.isPending || save.isPending

  return <section className="admin-panel admin-vendor-panel supplier-invoice-editor">
    <header><h2>{invoice.state === 'draft' ? 'Received invoice details' : 'Correct received invoice'}</h2></header>
    <form noValidate onSubmit={event => {
      event.preventDefault()
      const submitter = (event.nativeEvent as SubmitEvent).submitter
      const action = submitter?.getAttribute('value') === 'submit' ? 'submit' : 'save'
      const form = new FormData(event.currentTarget)
      if (action === 'submit' && ['supplier_number', 'supplier_business', 'invoice_date', 'received_date'].some(name => !String(form.get(name) ?? '').trim())) {
        setError('Enter the invoice number, supplier business, invoice date and received date.')
        return
      }
      setError('')
      save.mutate({ form, action })
    }}>
      <fieldset disabled={busy}>
        <div className="admin-form">
          <label className="admin-field">Supplier invoice number<input name="supplier_number" maxLength={100} defaultValue={seed?.supplier_number ?? ''} /></label>
          <label className="admin-field">Supplier business identity<input name="supplier_business" maxLength={200} defaultValue={seed?.supplier_business ?? invoice.vendor_name} /></label>
          <label className="admin-field">Invoice date<input type="date" name="invoice_date" max={today} defaultValue={seed?.invoice_date ?? ''} /></label>
          <label className="admin-field">Invoice received date<input type="date" name="received_date" max={today} defaultValue={seed?.received_date ?? today} /></label>
          <label className="admin-field">Currency<input value="INR" readOnly /></label>
          <label className="admin-field">Supplier tax registration (if applicable)<input name="supplier_tax_id" maxLength={80} defaultValue={seed?.supplier_tax_id ?? ''} /></label>
          <label className="admin-field">Original supplier-issued PDF<input type="file" accept="application/pdf,.pdf" onChange={event => setFile(event.target.files?.[0] ?? null)} /></label>
          <div className="admin-vendor-actions">
            <button type="button" className="admin-button" disabled={!file || busy} onClick={() => { setNotice(''); upload.mutate() }}>{document ? 'Upload replacement PDF' : 'Upload original PDF'}</button>
            {document && <span className="admin-vendor-breakable">{document.filename}</span>}
          </div>
        </div>
        {upload.isError && <p className="admin-error" role="alert">{upload.error.message}</p>}
        {notice && <p role="status">{notice}</p>}
        <h3>Eligible fulfilment items</h3>
        <label className="admin-field">Find fulfilment or product<input type="search" maxLength={120} value={search}
          onChange={event => { setSearch(event.target.value); setPage(1) }} /></label>
        {candidates.isLoading && <VendorLoading />}
        {candidates.isError && <p className="admin-error" role="alert">{candidates.error.message}</p>}
        {candidates.data && <>
          {candidates.data.rows.length ? <VendorTable columns={['Fulfilment', 'Product', 'Quantity', 'Agreed unit amount', 'Delivered', 'Add']}>
            {candidates.data.rows.map(item => <tr key={item.item_id}><td>{item.order_number}</td>
              <td>{item.product_name}{item.variant_description && <div>{item.variant_description}</div>}</td><td>{item.quantity}</td>
              <td>{invoiceMoney(item.agreed_unit_paise)}</td><td>{vendorDate(item.delivered_at ?? null)}</td>
              <td><button type="button" className="admin-button" aria-label={`Add ${item.product_name} from ${item.order_number}`}
                disabled={items.some(line => line.item_id === item.item_id) || items.length >= 100}
                onClick={() => setItems(previous => [...previous, { ...item, amount: '' }])}>Add item</button></td></tr>)}
          </VendorTable> : <VendorEmpty>No eligible fulfilment items match.</VendorEmpty>}
          <VendorPager page={page} total={candidates.data.count} change={setPage} />
        </>}
        <h3>Invoice lines</h3>
        {items.length ? <VendorTable columns={['Fulfilment', 'Product', 'Full quantity', 'Agreed unit amount', 'Supplier-reported unit amount', 'Line total', 'Remove']}>
          {items.map(item => <tr key={item.item_id}><td>{item.order_number}</td><td>{item.product_name}</td><td>{item.quantity}</td>
            <td>{invoiceMoney(item.agreed_unit_paise)}</td><td><input aria-label={`Reported unit amount for ${item.product_name} from ${item.order_number}`}
              inputMode="decimal" value={item.amount} onChange={event => {
                const amount = event.target.value
                setItems(previous => previous.map(line => line.item_id === item.item_id ? { ...line, amount } : line))
              }} /></td><td>{invoiceMoney(item.amount ? BigInt(parseInvoiceAmount(item.amount) ?? 0) * BigInt(item.quantity) : null)}</td>
            <td><button className="admin-button" type="button" aria-label={`Remove ${item.product_name} from ${item.order_number}`}
              onClick={() => setItems(previous => previous.filter(line => line.item_id !== item.item_id))}>Remove</button></td></tr>)}
        </VendorTable> : <VendorEmpty>Select fulfilment items to record the supplier’s claim.</VendorEmpty>}
        <dl className="supplier-invoice-totals">
          <div><dt>Agreed supply subtotal</dt><dd>{invoiceMoney(supplySubtotal)}</dd></div>
          <div><dt>Calculated line subtotal</dt><dd>{invoiceMoney(lineSubtotal)}</dd></div>
          <div><dt>Calculated invoice total</dt><dd>{invoiceMoney(calculatedTotal)}</dd></div>
        </dl>
        <div className="admin-form">
          <label className="admin-field">Supplier-reported subtotal (INR)<input name="subtotal_paise" inputMode="decimal" defaultValue={invoiceAmountInput(seed?.subtotal_paise ?? null)} /></label>
          <label className="admin-field">Supplier-reported total (INR)<input name="total_paise" inputMode="decimal" defaultValue={invoiceAmountInput(seed?.total_paise ?? null)} /></label>
          <label className="admin-field">Tax treatment<select value={taxMode} onChange={event => setTaxMode(event.target.value as TaxMode)}>
            <option value="none">No reported tax</option><option value="inclusive">Tax included in line amounts</option><option value="exclusive">Tax added to line amounts</option>
          </select></label>
          <label className="admin-field">Supplier-reported tax (INR)<input inputMode="decimal" value={taxMode === 'none' ? '0.00' : tax}
            disabled={taxMode === 'none'} onChange={event => setTax(event.target.value)} /></label>
          <label className="admin-field">Recorded adjustment (INR)<input inputMode="decimal" value={adjustment}
            onChange={event => setAdjustment(event.target.value)} /></label>
          <label className="admin-field">Adjustment explanation<input name="adjustment_reason" maxLength={2000} defaultValue={seed?.adjustment_reason ?? ''} /></label>
          <label className="admin-field">Shared notes<textarea name="shared_notes" maxLength={4000} defaultValue={seed?.shared_notes ?? ''} /></label>
          <label className="admin-field">Internal Admin notes<textarea name="internal_note" maxLength={4000} defaultValue={seed?.internal_note ?? ''} /></label>
        </div>
        {error && <p className="admin-error" role="alert">{error}</p>}
        <div className="admin-vendor-actions">
          <button className="admin-button" type="submit" value="save">Save draft</button>
          <button className="admin-button primary" type="submit" value="submit">{invoice.version ? 'Submit corrected invoice' : 'Record received invoice'}</button>
        </div>
      </fieldset>
    </form>
  </section>
}

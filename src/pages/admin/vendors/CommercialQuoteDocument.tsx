import type { CommercialVersion } from '../../../services/commercialQuotes'
import { vendorDate } from './format'
import { supplyMoney } from './commercialQuoteMoney'
import { VendorTable } from './shared'

export function CommercialQuoteDocument({ reference, version, accepted, status }: { reference: string; version: CommercialVersion; accepted: boolean; status?: string }) {
  return <article className="admin-commercial-document">
    <header><p>Factory1800</p><h2>Commercial Supply Quotation — Not a Tax Invoice or Purchase Order</h2>
      <p>{reference} · {version.number ? `Version ${version.number}` : 'Draft preview'}{accepted ? ' · Accepted' : version.sent_at ? ` · ${status ?? 'Sent'}` : ''}</p></header>
    <p><strong>{version.subject}</strong></p>
    <p>Supplier {version.vendor_business} · Quotation date {vendorDate(version.quote_date)} · Valid through {vendorDate(version.valid_until)}</p>
    <VendorTable columns={['Product and SKU', 'Unit supply price', 'Reference units', 'Preparation', 'Indicative amount']}>
      {version.lines.map(line => <tr key={line.id}>
        <td>{line.snapshot_name}{line.variant_name && ` · ${line.variant_name}`}{line.sku && <div>{line.sku}</div>}
          {line.customization && <div>Customization available</div>}{line.notes && <div>{line.notes}</div>}</td>
        <td>{supplyMoney(line.unit_price_paise)}</td><td>{line.reference_quantity}</td>
        <td>{line.preparation_days} days</td><td>{supplyMoney(line.total_paise)}</td>
      </tr>)}
    </VendorTable>
    <p><strong>Indicative quotation value {supplyMoney(version.total_paise)}</strong></p>
    <p>Reference quantities are for comparison and carry no purchase commitment.</p>
    {version.terms && <><h3>Commercial terms</h3><p className="admin-commercial-text">{version.terms}</p></>}
    {version.tax_terms && <><h3>Price inclusion terms</h3><p className="admin-commercial-text">{version.tax_terms}</p></>}
    {version.shared_notes && <><h3>Shared notes</h3><p className="admin-commercial-text">{version.shared_notes}</p></>}
  </article>
}

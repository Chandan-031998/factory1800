import type { SettlementStatement } from '../../../services/catalogSettlements'
import { invoiceMoney } from './invoiceAmounts'

export function settlementCsv(statement: SettlementStatement, advice = false) {
  const rows: (string | number | null | undefined)[][] = [
    [advice ? 'Payment advice' : 'Settlement statement',statement.reference],
    ['Factory1800',statement.company.business_name,statement.company.business_address,statement.company.support_email],
    ['Vendor',statement.vendor_name,statement.vendor_contact], ['Period',statement.cycle_start,statement.cycle_end],
    ['Currency','INR'], ['Gross',invoiceMoney(statement.gross_paise)], ['Deductions',invoiceMoney(statement.deductions_paise)],
    ['Net payable',invoiceMoney(statement.payable_paise)], ['Confirmed payment',invoiceMoney(statement.confirmed_paise)],
    ['Remaining balance',invoiceMoney(statement.remaining_paise)], ['Payment date',statement.payment_date], ['Payment method',statement.payment_method],
    ['Payment reference',statement.payment_reference],
  ]
  if (!advice) {
    rows.push(['Fulfilment','Customer order','Type','Product','Quantity','Agreed unit amount','Ledger amount','Reason'])
    for (const line of statement.lines) {
      rows.push([line.order_reference,line.customer_order_reference,line.type,null,null,null,invoiceMoney(line.amount_paise),line.reason])
      for (const item of line.items) rows.push([line.order_reference,line.customer_order_reference,'Item',item.name,item.quantity,invoiceMoney(item.unit_paise)])
    }
    for (const invoice of statement.invoices) rows.push(['Supplier invoice',invoice.supplier_number,invoice.reference,invoice.version])
  }
  return rows.map(row => row.map(value => {
    const text = String(value ?? '')
    return `"${(/^[\s]*[=+@-]|^[\t\r\n]/.test(text) ? "'" : '') + text.replaceAll('"','""')}"`
  }).join(',')).join('\r\n')
}

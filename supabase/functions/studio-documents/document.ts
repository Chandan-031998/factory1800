import { PDFDocument, StandardFonts, rgb } from 'npm:pdf-lib@1.17.1'
import { wrap, type QuotationDocument } from '../customisation-quotation-pdf/quotation.ts'

export type StudioDocument = {
  title: string; number?: string; reference: string; issued_at: string; party: string; address?: string; email?: string
  company: Record<string,string>; quotation?: QuotationDocument
  settlement?: Record<string,number>; entries: {label:string;amount:number;reference:string;date:string}[]
}
const amount = (paise: number) => `INR ${(paise/100).toLocaleString('en-IN',{minimumFractionDigits:2,maximumFractionDigits:2})}`
const date = (value: string) => new Intl.DateTimeFormat('en-IN',{dateStyle:'medium',timeZone:'Asia/Kolkata'}).format(new Date(value))
const words = (value: string) => value.replaceAll('_',' ')

export async function writeStudioPdf(data: StudioDocument) {
  const pdf = await PDFDocument.create()
  const regular = await pdf.embedFont(StandardFonts.Helvetica)
  const bold = await pdf.embedFont(StandardFonts.HelveticaBold)
  const accent = rgb(.45,.07,.17)
  let page = pdf.addPage([595,842])
  let y = 785
  function line(value: string, heading = false) {
    const font = heading ? bold : regular
    const size = heading ? 14 : 10
    for (const row of wrap(value,font,size,499)) {
      if (y<58) { page = pdf.addPage([595,842]); y=785 }
      page.drawText(row,{x:48,y,size,font,color:heading?accent:rgb(.18,.13,.15)})
      y-=size+6
    }
  }
  pdf.setTitle(data.title)
  if (data.company.brand_name) {
    line(data.company.brand_name,true)
    if (data.company.parent_brand) line('A Venture of '+data.company.parent_brand)
    if (data.title !== 'Vendor settlement statement') line('Sold by')
  }
  line(data.company.business_name,true)
  if (data.company.constitution) line('('+data.company.constitution+')')
  line(data.company.business_address)
  if (data.company.gst_number) line(`GSTIN ${data.company.gst_number}`)
  if (data.company.cin) line('CIN '+data.company.cin)
  if (data.company.support_email) line('Customer Support Email '+data.company.support_email)
  if (data.company.support_phone) line('Customer Support Phone '+data.company.support_phone)
  y-=12
  line(data.title,true)
  line(`${data.number??data.reference}  |  ${date(data.issued_at)}`)
  line(`Order reference ${data.reference}`)
  y-=10
  line(data.party)
  if (data.address) line(data.address)
  if (data.email) line(data.email)
  if (data.quotation) {
    y-=10
    line(`Quotation ${data.quotation.number}`,true)
    for (const item of data.quotation.items) line(`${item.description}  |  ${item.quantity} × ${amount(item.unit_price_paise)}  |  ${amount(item.line_total_paise)}`)
    line(`Subtotal ${amount(data.quotation.subtotal_paise)}  |  Discount ${amount(data.quotation.discount_paise)}`)
    line(`Applicable tax ${amount(data.quotation.tax_paise)} (${data.quotation.tax_bps/100}%)  |  Total ${amount(data.quotation.total_paise)}`)
  }
  if (data.settlement) for (const [label,value] of Object.entries(data.settlement)) line(`${words(label)}  |  ${amount(value)}`)
  if (data.entries.length) {
    y-=10
    line('Transactions',true)
    for (const entry of data.entries) line(`${date(entry.date)}  |  ${words(entry.label)}  |  ${amount(entry.amount)}  |  ${entry.reference}`)
  }
  return new Uint8Array(await pdf.save())
}


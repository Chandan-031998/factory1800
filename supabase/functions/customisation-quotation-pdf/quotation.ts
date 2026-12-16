import { PDFDocument, StandardFonts, rgb, type PDFFont, type PDFPage } from 'npm:pdf-lib@1.17.1'

export interface QuotationDocument {
  pricing_basis?: 'configured' | 'quoted'
  number: string; request_reference: string; customer_name: string; product_name: string
  quotation_date: string; valid_until: string; estimated_delivery: string | null; production_days: number
  subtotal_paise: number; discount_paise: number; tax_paise: number; total_paise: number
  advance_paise: number; remaining_paise: number; advance_bps: number; tax_bps: number; terms: string
  company?: {business_name?:string;business_address?:string;gst_number?:string} | null
  customer_email?:string|null; delivery_pin?:string|null
  items: { description: string; component: string; quantity: number; unit_price_paise: number; line_total_paise: number }[]
}
const dimensions: [number, number] = [595.28, 841.89]
const margin = 46
const ink = rgb(.16,.12,.14)
const muted = rgb(.40,.34,.37)
const accent = rgb(.45,.07,.17)
const surface = rgb(.97,.94,.93)
const line = rgb(.90,.85,.85)
const money = (value: number) => new Intl.NumberFormat('en-IN',{minimumFractionDigits:2,maximumFractionDigits:2}).format(value/100)
const date = (value?: string | null) => value ? new Intl.DateTimeFormat('en-IN',{dateStyle:'medium',timeZone:'UTC'}).format(new Date(value)) : 'To be confirmed'

function printable(value: string, font: PDFFont) {
  return Array.from(value).map(character => {
    if (character === '\n') return character
    if (/\s/u.test(character)) return ' '
    try { font.encodeText(character); return character }
    catch { return '?' }
  }).join('')
}
export function wrap(value: string, font: PDFFont, size: number, max: number) {
  const lines: string[] = []
  for (const paragraph of printable(value,font).split('\n')) {
    let current = ''
    for (const word of paragraph.split(/\s+/).filter(Boolean)) {
      const joined = current ? current + ' ' + word : word
      if (font.widthOfTextAtSize(joined,size)<=max) current=joined
      else {
        if (current) lines.push(current)
        current=''
        for (const character of word) {
          if (font.widthOfTextAtSize(current+character,size)>max) { lines.push(current); current='' }
          current+=character
        }
      }
    }
    lines.push(current)
  }
  return lines
}

export async function createQuotationPdf(quote: QuotationDocument) {
  const pdf = await PDFDocument.create()
  const configured = quote.pricing_basis==='configured'
  pdf.setTitle(`Factory1800 ${configured?'price confirmation':'quotation'} ${quote.number}`)
  pdf.setAuthor('Factory1800 Custom Studio')
  const regular = await pdf.embedFont(StandardFonts.Helvetica)
  const bold = await pdf.embedFont(StandardFonts.HelveticaBold)
  let page: PDFPage = pdf.addPage(dimensions)
  let y = 735
  const draw = (value: string,x: number,at: number,size = 10,font = regular, color = ink) =>
    page.drawText(printable(value,font), { x,y:at,size,font,color })
  const right = (value: string,x: number,at: number,size = 10,font = regular) =>
    draw(value,x-font.widthOfTextAtSize(printable(value,font),size),at,size,font)

  function paintPage() {
    page.drawRectangle({ x:0,y:0,width:dimensions[0],height:dimensions[1],color:rgb(1,1,1) })
    page.drawRectangle({ x:0,y:dimensions[1]-8,width:dimensions[0],height:8,color:accent })
    draw('FACTORY1800',margin,790,22,bold,accent)
    draw('CUSTOM STUDIO',margin,772,9,bold,muted)
    right(quote.number,dimensions[0]-margin,791,11,bold)
    right(`Request ${quote.request_reference}`,dimensions[0]-margin,773,9)
    y=735
  }
  function newPage() { page=pdf.addPage(dimensions); paintPage() }
  function ensure(height: number) { if (y-height<60) newPage() }
  function paragraph(text: string, font = regular,size = 10) {
    for (const row of wrap(text,font,size,dimensions[0]-margin*2)) {
      ensure(size+5)
      draw(row,margin,y,size,font)
      y-=size+5
    }
  }
  function rule(at: number) {
    page.drawLine({start:{x:margin,y:at},end:{x:dimensions[0]-margin,y:at},color:line,thickness:.75})
  }
  function itemHeading() {
    page.drawRectangle({x:margin,y:y-18,width:dimensions[0]-margin*2,height:28,color:surface})
    draw('ITEM',margin+10,y-7,9,bold)
    right('QTY',353,y-7,9,bold)
    right('UNIT (INR)',449,y-7,9,bold)
    right('AMOUNT (INR)',dimensions[0]-margin-8,y-7,9,bold)
    y-=32
  }
  paintPage()
  paragraph(configured?'Customisation price confirmation':'Customisation quotation', bold, 27)
  y -= 8
  paragraph(quote.product_name,bold,13)
  paragraph(`Prepared for ${quote.customer_name}`)
  if (quote.customer_email) paragraph(quote.customer_email)
  if (quote.delivery_pin) paragraph(`Delivery PIN ${quote.delivery_pin}`)
  if (quote.company?.business_name) paragraph(quote.company.business_name,bold)
  if (quote.company?.business_address) paragraph(quote.company.business_address)
  if (quote.company?.gst_number) paragraph(`GSTIN ${quote.company.gst_number}`)
  y-=8
  paragraph(`Issued ${date(quote.quotation_date)}   |   Valid through ${date(quote.valid_until)}`)
  paragraph(`Production ${quote.production_days} days   |   Estimated delivery ${date(quote.estimated_delivery)}`)
  y-=17
  ensure(48); itemHeading()
  for (const item of quote.items) {
    const itemLines = wrap(item.description,regular,10,265)
    const rowHeight = itemLines.length*13+25
    if (y-rowHeight<60) { newPage(); itemHeading() }
    itemLines.forEach((text,index)=>draw(text,margin+10,y-index*13))
    draw(item.component[0].toUpperCase()+item.component.slice(1),margin+10,y-itemLines.length*13,8,regular,muted)
    right(String(item.quantity),353,y)
    right(money(item.unit_price_paise),449,y)
    right(money(item.line_total_paise),dimensions[0]-margin-8,y)
    y-=rowHeight
    rule(y+11)
  }
  y-=8
  ensure(150)
  const totalRows: [string,number][] = [
    ['Subtotal',quote.subtotal_paise],['Discount',quote.discount_paise],
    [`Tax (${quote.tax_bps/100}%)`,quote.tax_paise],[configured?'Confirmed price':'Final quotation',quote.total_paise],
    [`Advance (${quote.advance_bps/100}%)`,quote.advance_paise],['Remaining balance',quote.remaining_paise],
  ]
  for (const [index,[label,amount]] of totalRows.entries()) {
    if (index===3) page.drawRectangle({x:margin,y:y-8,width:dimensions[0]-margin*2,height:22,color:surface})
    draw(label,margin+10,y,10,index===3?bold:regular)
    right(`INR ${money(amount)}`,dimensions[0]-margin-8,y,10,index===3?bold:regular)
    y-=21
  }
  if (quote.terms) {
    y-=13
    ensure(55); paragraph('Terms and conditions',bold,13)
    paragraph(quote.terms)
  }
  const pages=pdf.getPages()
  pages.forEach((p,index)=>{
    p.drawLine({start:{x:margin,y:43},end:{x:dimensions[0]-margin,y:43},color:line,thickness:.75})
    p.drawText('Factory1800 Custom Studio',{x:margin,y:27,size:8,font:regular,color:muted})
    const label=`${index+1} / ${pages.length}`
    p.drawText(label,{x:dimensions[0]-margin-regular.widthOfTextAtSize(label,8),y:27,size:8,font:regular,color:muted})
  })
  return pdf.save()
}

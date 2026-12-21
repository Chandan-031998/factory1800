import { createClient } from 'npm:@supabase/supabase-js@2'
import { PDFDocument, StandardFonts, rgb } from 'npm:pdf-lib@1.17.1'

const cors={'Access-Control-Allow-Origin':'*','Access-Control-Allow-Headers':'authorization, x-client-info, apikey, content-type'}
const reply=(body:unknown,status=200)=>Response.json(body,{status,headers:{...cors,'Content-Type':'application/json'}})

Deno.serve(async(request)=>{
  if(request.method==='OPTIONS')return new Response('ok',{headers:cors})
  if(request.method!=='POST')return reply({error:'Method not allowed'},405)
  const authorization=request.headers.get('Authorization'),url=Deno.env.get('SUPABASE_URL'),anon=Deno.env.get('SUPABASE_ANON_KEY'),serviceKey=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  if(!authorization)return reply({error:'Authentication required'},401)
  if(!url||!anon||!serviceKey)return reply({error:'Server configuration is incomplete'},500)
  const caller=createClient(url,anon,{global:{headers:{Authorization:authorization}}}),admin=createClient(url,serviceKey)
  const{data:userData,error:userError}=await caller.auth.getUser();if(userError||!userData.user)return reply({error:'Invalid session'},401)
  const{order_id}=await request.json();if(typeof order_id!=='string')return reply({error:'order_id is required'},400)
  const orderResult=await admin.from('orders').select('*').eq('id',order_id).single();if(orderResult.error)return reply({error:'Order not found'},404)
  const initialOrder=orderResult.data,owner=initialOrder.user_id===userData.user.id
  if(!owner){const allowed=await caller.rpc('core_can_manage_orders');if(allowed.data!==true)return reply({error:'Order not found'},404)}
  if(!['confirmed','processing','packed','shipped','out_for_delivery','delivered','return_requested','returned'].includes(initialOrder.status))return reply({error:'Invoice is unavailable for this order state'},409)
  const existing=await admin.from('invoices').select('*').eq('order_id',initialOrder.id).maybeSingle()
  if(existing.data){const signed=await admin.storage.from('invoices').createSignedUrl(existing.data.storage_path,300);return signed.error?reply({error:signed.error.message},500):reply({url:signed.data.signedUrl,invoice_number:existing.data.invoice_number})}
  if(existing.error)return reply({error:'Unable to check issued invoices'},500)
  const reservation=await admin.rpc('reserve_storefront_invoice',{target:initialOrder.id})
  if(reservation.error)return reply({error:reservation.error.code==='22023'?reservation.error.message:'Unable to reserve an invoice number'},reservation.error.code==='22023'?409:500)
  const {number:invoiceNumber,company,issued_at:issuedAt,fulfilment_invoice:fulfilmentInvoice}=reservation.data
  const order=fulfilmentInvoice?.order??initialOrder
  let items=fulfilmentInvoice?.items
  if(!items){
    const itemsResult=await admin.from('order_items').select('*').eq('order_id',order.id).order('id')
    if(itemsResult.error)return reply({error:'Unable to prepare invoice'},500)
    items=itemsResult.data??[]
  }
  const shipping=order.billing_address??order.shipping_address,pdf=await PDFDocument.create()
  let page=pdf.addPage([595,842])
  const regular=await pdf.embedFont(StandardFonts.Helvetica),bold=await pdf.embedFont(StandardFonts.HelveticaBold)
  let y=790
  const write=(text:string,size=10,isBold=false)=>{
    const font=isBold?bold:regular
    for(const row of text.replace(/[^\x20-\x7E\n]/g,'').split('\n')){
      let line=''
      for(const character of row){
        if(font.widthOfTextAtSize(line+character,size)>499){
          if(y<55){page=pdf.addPage([595,842]);y=790}
          page.drawText(line.trimEnd(),{x:48,y,size,font,color:rgb(.12,.08,.08)});y-=size+6;line=''
        }
        line+=character
      }
      if(y<55){page=pdf.addPage([595,842]);y=790}
      page.drawText(line,{x:48,y,size,font,color:rgb(.12,.08,.08)});y-=size+8
    }
  }
  write(company.brand_name,16,true)
  write('A Venture of '+company.parent_brand,10)
  write('Sold by',10)
  write(company.business_name,16,true)
  write('('+company.constitution+')',10)
  write(company.business_address,9)
  write('GSTIN: '+company.gst_number,9)
  if(company.cin)write('CIN: '+company.cin,9)
  if(company.support_email)write('Customer Support Email: '+company.support_email,9)
  if(company.support_phone)write('Customer Support Phone: '+company.support_phone,9)
  y-=12
  write('INVOICE  '+invoiceNumber,14,true)
  write('Order: '+order.order_number+'    Issued: '+new Date(issuedAt).toLocaleDateString('en-IN',{timeZone:'Asia/Kolkata'}),9)
  y-=8
  write('Bill to',10,true)
  write([shipping.recipient_name,shipping.line1,shipping.line2,shipping.city,shipping.state,shipping.postal_code].filter(Boolean).join(', '),9)
  y-=12
  write('Item                                      Qty      Unit       Total',9,true)
  for(const item of items)write(`${String(item.product_name).slice(0,38).padEnd(40)} ${String(item.quantity).padStart(3)}   INR ${(item.unit_price_paise/100).toFixed(2).padStart(9)}  INR ${(item.line_total_paise/100).toFixed(2)}`,8)
  y-=12;write(`Subtotal: INR ${(order.subtotal_paise/100).toFixed(2)}`,10);write(`Discount: INR ${(order.discount_paise/100).toFixed(2)}`,10);write(`Shipping: INR ${(order.shipping_paise/100).toFixed(2)}`,10);write(`Tax: INR ${(order.tax_paise/100).toFixed(2)}`,10);write(`Total: INR ${(order.total_paise/100).toFixed(2)}`,13,true);write(`Payment method: ${String(order.payment_method).toUpperCase()} (${order.payment_status})`,9)
  const bytes=await pdf.save(),path=order.user_id+'/'+invoiceNumber.replaceAll('/','-')+'.pdf'
  const upload=await admin.storage.from('invoices').upload(path,bytes,{contentType:'application/pdf',upsert:false})
  if(upload.error){
    const {data:stored,error}=await admin.storage.from('invoices').exists(path)
    if(error||!stored)return reply({error:'Unable to save invoice PDF'},500)
  }
  const saved=await admin.from('invoices').upsert({order_id:order.id,invoice_number:invoiceNumber,storage_path:path,issued_at:issuedAt},
    {onConflict:'order_id',ignoreDuplicates:true})
  if(saved.error)return reply({error:'Unable to save invoice record'},500)
  const signed=await admin.storage.from('invoices').createSignedUrl(path,300)
  return signed.error?reply({error:'Unable to download invoice'},500):reply({url:signed.data.signedUrl,invoice_number:invoiceNumber})
})

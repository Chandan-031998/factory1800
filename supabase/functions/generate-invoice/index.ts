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
  const order=orderResult.data,owner=order.user_id===userData.user.id
  if(!owner){const[administrator,manager]=await Promise.all([caller.rpc('is_administrator'),caller.rpc('has_permission',{requested_permission:'orders.manage'})]);if(!administrator.data&&!manager.data)return reply({error:'Not authorised'},403)}
  if(!['confirmed','processing','packed','shipped','out_for_delivery','delivered','return_requested','returned'].includes(order.status))return reply({error:'Invoice is unavailable for this order state'},409)
  const existing=await admin.from('invoices').select('*').eq('order_id',order.id).maybeSingle()
  if(existing.data){const signed=await admin.storage.from('invoices').createSignedUrl(existing.data.storage_path,300);return signed.error?reply({error:signed.error.message},500):reply({url:signed.data.signedUrl,invoice_number:existing.data.invoice_number})}
  const[itemsResult,settingsResult]=await Promise.all([admin.from('order_items').select('*').eq('order_id',order.id),admin.from('website_settings').select('key,value').in('key',['business_name','business_address','gst_number','invoice_prefix'])])
  if(itemsResult.error||settingsResult.error)return reply({error:'Unable to prepare invoice'},500)
  const settings=Object.fromEntries((settingsResult.data??[]).map((item)=>[item.key,item.value])),business=String(settings.business_name??''),address=String(settings.business_address??''),gst=String(settings.gst_number??''),prefix=String(settings.invoice_prefix??'F18-INV')
  if(!business.trim()||!address.trim()||!gst.trim())return reply({error:'Business address and GST details must be configured by an administrator before invoices can be issued.'},409)
  const invoiceNumber=`${prefix}-${order.order_number.replace(/^F18-/,'')}`,shipping=order.billing_address??order.shipping_address,pdf=await PDFDocument.create(),page=pdf.addPage([595,842]),regular=await pdf.embedFont(StandardFonts.Helvetica),bold=await pdf.embedFont(StandardFonts.HelveticaBold)
  let y=790;const write=(text:string,size=10,isBold=false)=>{page.drawText(text.replace(/[^\x20-\x7E]/g,''),{x:48,y,size,font:isBold?bold:regular,color:rgb(.12,.08,.08)});y-=size+8}
  write(business,20,true);write(address,9);write(`GSTIN: ${gst}`,9);y-=12;write(`TAX INVOICE  ${invoiceNumber}`,14,true);write(`Order: ${order.order_number}    Issued: ${new Date().toLocaleDateString('en-IN')}`,9);y-=8;write('Bill to',10,true);write(`${shipping.recipient_name??''}, ${shipping.line1??''}, ${shipping.city??''}, ${shipping.state??''} ${shipping.postal_code??''}`,9);y-=12;write('Item                                      Qty      Unit       Total',9,true)
  for(const item of itemsResult.data??[])write(`${String(item.product_name).slice(0,38).padEnd(40)} ${String(item.quantity).padStart(3)}   INR ${(item.unit_price_paise/100).toFixed(2).padStart(9)}  INR ${(item.line_total_paise/100).toFixed(2)}`,8)
  y-=12;write(`Subtotal: INR ${(order.subtotal_paise/100).toFixed(2)}`,10);write(`Discount: INR ${(order.discount_paise/100).toFixed(2)}`,10);write(`Shipping: INR ${(order.shipping_paise/100).toFixed(2)}`,10);write(`Tax: INR ${(order.tax_paise/100).toFixed(2)}`,10);write(`Total: INR ${(order.total_paise/100).toFixed(2)}`,13,true);write(`Payment method: ${String(order.payment_method).toUpperCase()} (${order.payment_status})`,9)
  const bytes=await pdf.save(),path=`${order.user_id}/${invoiceNumber}.pdf`,upload=await admin.storage.from('invoices').upload(path,bytes,{contentType:'application/pdf',upsert:false});if(upload.error)return reply({error:upload.error.message},500)
  const saved=await admin.from('invoices').insert({order_id:order.id,invoice_number:invoiceNumber,storage_path:path}).select().single();if(saved.error)return reply({error:saved.error.message},500)
  const signed=await admin.storage.from('invoices').createSignedUrl(path,300);return signed.error?reply({error:signed.error.message},500):reply({url:signed.data.signedUrl,invoice_number:invoiceNumber})
})

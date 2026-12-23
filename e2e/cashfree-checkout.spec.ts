import { expect, test } from '@playwright/test'

const id=(n:number)=>`00000000-0000-4000-8000-${String(n).padStart(12,'0')}`
const user={id:id(901),email:'cashfree-fixture@example.test',app_metadata:{},user_metadata:{},aud:'authenticated'}
const orderId=id(904)
const product={id:id(902),slug:'fixture-item',name:'Fixture item',price:10000,variants:[{id:id(903),available:true,price:10000}]}
const item={variant_id:id(903),product_id:product.id,name:product.name,quantity:1,unit_price_paise:10000}

for(const [width,delivery] of [[320,'standard'],[768,'same-day'],[768,'next-day']] as const)test(`Cashfree ${delivery} checkout and backend verification at ${width}px`,async({page})=>{
  await page.setViewportSize({width,height:860})
  const exp=Math.floor(Date.now()/1000)+3600
  const encode=(value:object)=>Buffer.from(JSON.stringify(value)).toString('base64url')
  await page.addInitScript(({name,session,cart})=>{
    localStorage.setItem(name,JSON.stringify(session))
    if(!localStorage.getItem('fact18-shopping'))localStorage.setItem('fact18-shopping',JSON.stringify({state:{cart},version:0}))
  },{
    name:`sb-${process.env.E2E_SUPABASE_REF??'xfrrpvwaenbagwdguxbn'}-auth-token`,
    session:{access_token:`${encode({alg:'none'})}.${encode({sub:user.id,aal:'aal1',exp})}.fixture`,user,expires_at:exp,refresh_token:'fixture'},
    cart:[{productId:product.id,variantId:id(903),quantity:1}],
  })
  const onlineRequests:string[]=[]
  const startsAt=new Date(Date.now()+(delivery==='next-day'?86400000:0)).toISOString()
  const deliveryPromise={lane_id:id(908),starts_at:startsAt,ends_at:new Date(Date.parse(startsAt)+3600000).toISOString()}
  const expectedTerms=delivery==='standard'?{total_paise:10000}:{total_paise:11500,delivery_promise:deliveryPromise}
  const status={id:orderId,order_number:'FIXTURE-CF',status:'pending',payment_status:'pending',state:'pending',
    expires_at:new Date(Date.now()+600000).toISOString(),amount_paise:10000,paid_paise:null,payment_reference:null,attempt_status:'FAILED'}
  let starts=0
  let allowVerify=false
  await page.route('https://sdk.cashfree.com/js/v3/cashfree.js',route=>route.fulfill({
    contentType:'application/javascript',
    body:"window.Cashfree = ({mode}) => ({checkout: async ({paymentSessionId}) => { if(mode !== 'sandbox' || paymentSessionId !== 'session_mock123456789') throw new Error('Unexpected SDK input'); sessionStorage.setItem('fixture-hosted-checkout',paymentSessionId) }});",
  }))
  await page.route('https://*.supabase.co/**',async route=>{
    const pathname=new URL(route.request().url()).pathname
    const endpoint=pathname.split('/').at(-1)
    let body:unknown=[]
    if(pathname.endsWith('/auth/v1/user'))body=user
    else if(endpoint==='core_storefront_cod_enabled')body=false
    else if(endpoint==='core_delivery_checkout')body=true
    else if(endpoint==='search_catalog')body={total:1,items:[product]}
    else if(endpoint==='carts')body={id:id(905)}
    else if(endpoint==='cart_items'&&route.request().method()==='GET')body=[{variant_id:id(903),quantity:1}]
    else if(endpoint==='product_variants')body=[{id:id(903),product_id:product.id,attributes:{}}]
    else if(endpoint==='shipping_methods')body=[{id:id(907),code:'standard',name:'Standard delivery',estimated_days_min:3,estimated_days_max:7}]
    else if(endpoint==='core_hd2_checkout_offer')body=delivery==='standard'?null:{
      subtotal_paise:10000,total_paise:11500,invalid_items:0,shipping_paise:1500,delivery_promise:deliveryPromise,checkout_terms:expectedTerms,items:[item],
    }
    else if(endpoint==='calculate_cart'||endpoint==='core_logistics_quote')body={subtotal_paise:10000,total_paise:10000,invalid_items:0,shipping_paise:0,checkout_terms:{total_paise:10000},items:[item]}
    else if(endpoint==='cashfree-checkout'){
      const input=route.request().postDataJSON()
      onlineRequests.push(input.action)
      if(input.action==='capabilities')body={online:true,refunds:false}
      if(input.action==='start'){
        starts++
        expect(route.request().headers()['idempotency-key']).toMatch(/^[\da-f-]{36}$/)
        expect(input.checkout.checkout_terms).toEqual(expectedTerms)
        body={id:orderId,state:'pending'}
      }
      if(input.action==='status')body=status
      if(input.action==='resume')body={id:orderId,state:'pending',mode:'sandbox',payment_session_id:'session_mock123456789'}
      if(input.action==='refresh')body=allowVerify?{...status,state:'paid',status:'confirmed',
        paid_paise:10000,payment_status:'paid',payment_reference:'FIXTURE-PAY',attempt_status:'SUCCESS'}:status
    }
    await route.fulfill({status:200,json:body})
  })
  await page.goto('/checkout')
  await page.getByLabel('Full name').fill('Test Customer')
  await page.getByLabel('Phone').fill('9876543210')
  await page.getByRole('textbox',{name:'Address',exact:true}).fill('Test lane')
  await page.getByLabel('City').fill('Mysuru')
  await page.getByLabel('State').fill('Karnataka')
  await page.getByLabel('PIN code').fill('570001')
  await expect(page.getByRole('radio',{name:'Cash on Delivery'})).toHaveCount(0)
  if(delivery==='standard'){
    await expect(page.getByRole('radio',{name:/Same-day delivery|Next available delivery window/})).toHaveCount(0)
    await page.getByRole('radio',{name:'Pay online with Cashfree (sandbox)'}).check()
  }else{
    await page.getByRole('radio',{name:delivery==='same-day'?/Same-day delivery/:/Next available delivery window/}).check()
    await expect(page.getByRole('radio',{name:'Pay online with Cashfree (sandbox)'})).toBeChecked()
  }
  await expect.poll(()=>page.evaluate(()=>document.documentElement.scrollWidth)).toBeLessThanOrEqual(width)
  await page.getByRole('button',{name:'Continue to payment'}).click()
  await expect(page).toHaveURL(new RegExp('/payment/return\\?id='+orderId))
  await expect(page.getByRole('heading',{name:'Payment attempt failed'})).toBeVisible()
  await page.getByRole('button',{name:'Retry payment'}).click()
  await expect.poll(()=>page.evaluate(()=>sessionStorage.getItem('fixture-hosted-checkout'))).toBe('session_mock123456789')
  await expect(page.getByRole('heading',{name:'Payment attempt failed'})).toBeVisible()
  await page.reload()
  await expect(page.getByRole('button',{name:'Retry payment'})).toBeVisible()
  expect(starts).toBe(1)
  allowVerify=true
  await page.goto(`/payment/return?id=${orderId}&returned=1`)
  await expect(page.getByRole('heading',{name:'Payment verified'})).toBeVisible()
  await expect(page.getByRole('link',{name:'Order details'})).toHaveAttribute('href','/account/orders/'+orderId)
  await expect.poll(()=>page.evaluate(()=>document.documentElement.scrollWidth)).toBeLessThanOrEqual(width)
  expect(onlineRequests).toContain('refresh')
})

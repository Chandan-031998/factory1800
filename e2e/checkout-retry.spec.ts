import { expect,test } from '@playwright/test'

const id = (n:number)=>`00000000-0000-4000-8000-${String(n).padStart(12,'0')}`

test('checkout retries the same committed intent and confirms even if order detail is unavailable',async ({page})=>{
  const user={id:id(640),email:'checkout@example.test',app_metadata:{},user_metadata:{},aud:'authenticated'}
  const exp=Math.floor(Date.now()/1000)+3600
  const encode=(value:object)=>Buffer.from(JSON.stringify(value)).toString('base64url')
  await page.addInitScript(({name,session,cart})=>{
    localStorage.setItem(name,JSON.stringify(session))
    localStorage.setItem('fact18-shopping',JSON.stringify({state:{cart},version:0}))
  },{
    name:`sb-${process.env.E2E_SUPABASE_REF ?? 'xfrrpvwaenbagwdguxbn'}-auth-token`,
    session:{access_token:`${encode({alg:'none'})}.${encode({sub:user.id,aal:'aal1',exp})}.fixture`,user,expires_at:exp,refresh_token:'fixture'},
    cart:[{productId:id(641),variantId:id(642),quantity:2,colour:'Blue',size:'M'},{productId:id(643),variantId:id(644),quantity:1,colour:'Red',size:'S'}],
  })
  const keys:string[]=[]
  await page.route('https://*.supabase.co/**',async route=>{
    const url=new URL(route.request().url())
    const endpoint=url.pathname.split('/').at(-1)
    let body:unknown=[]
    if (url.pathname.endsWith('/auth/v1/user')) body=user
    else if(endpoint==='core_storefront_cod_enabled')body=true
    else if(endpoint==='core_delivery_checkout')body=true
    else if (endpoint==='search_catalog') body={total:2,items:[
      {id:id(641),slug:'fixture-first',name:'Fixture first',price:10000,variants:[{id:id(642),available:true,price:10000}]},
      {id:id(643),slug:'fixture-second',name:'Fixture second',price:10000,variants:[{id:id(644),available:true,price:10000}]},
    ]}
    else if (endpoint==='carts') body={id:id(646)}
    else if (endpoint==='cart_items' && route.request().method()==='GET') body=[{variant_id:id(642),quantity:2},{variant_id:id(644),quantity:1}]
    else if (endpoint==='product_variants') body=[{id:id(642),product_id:id(641),attributes:{}},{id:id(644),product_id:id(643),attributes:{}}]
    else if (endpoint==='calculate_cart'||endpoint==='core_logistics_quote') body={subtotal_paise:30000,total_paise:30000,shipping_paise:0,invalid_items:0,checkout_terms:{total_paise:30000},items:[{variant_id:id(642),product_id:id(641),name:'Fixture first',quantity:2,unit_price_paise:10000},{variant_id:id(644),product_id:id(643),name:'Fixture second',quantity:1,unit_price_paise:10000}]}
    else if (endpoint==='create-order') {
      keys.push(route.request().headers()['idempotency-key'])
      if(keys.length===1) return route.fulfill({status:503,json:{message:'Confirmation response unavailable'}})
      body={order_id:id(645)}
    } else if (endpoint==='orders') return route.fulfill({status:503,json:{message:'Order details temporarily unavailable'}})
    await route.fulfill({status:200,json:body})
  })
  const fillAddress=async()=>{
    await page.getByLabel('Full name').fill('Test Customer')
    await page.getByLabel('Phone').fill('9876543210')
    await page.getByRole('textbox',{name:'Address',exact:true}).fill('Test lane')
    await page.getByLabel('City').fill('Mysuru')
    await page.getByLabel('State').fill('Karnataka')
    await page.getByLabel('PIN code').fill('570001')
  }
  await page.goto('/checkout')
  await fillAddress()
  await expect(page.getByText('Fixture first', {exact:true})).toBeVisible()
  await page.getByRole('button',{name:'Place COD order'}).click()
  await expect(page.getByRole('alert')).toContainText('Edge Function')
  await page.reload()
  await fillAddress()
  await page.getByRole('button',{name:'Place COD order'}).click()
  await expect(page.getByRole('heading',{name:'Thank you for your order.'})).toBeVisible()
  expect(keys).toHaveLength(2)
  expect(keys[0]).toMatch(/^[a-f\d-]{36}$/)
  expect(keys[0]).toBe(keys[1])
})

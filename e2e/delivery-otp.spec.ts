import {expect,test} from '@playwright/test'

const order='00000000-0000-4000-8000-000000001401'
const buyer='00000000-0000-4000-8000-000000001402'
const parcel='00000000-0000-4000-8000-000000001403'
const other='00000000-0000-4000-8000-000000001404'

test('Order Details securely issues a code for the selected out-for-delivery parcel only',async({page})=>{
  const exp=Math.floor(Date.now()/1000)+3600
  const encode=(value:object)=>Buffer.from(JSON.stringify(value)).toString('base64url')
  const user={id:buyer,email:'delivery-fixture@example.test',aud:'authenticated',app_metadata:{},user_metadata:{}}
  await page.addInitScript(({key,session})=>localStorage.setItem(key,JSON.stringify(session)),{
    key:`sb-${process.env.E2E_SUPABASE_REF??'xfrrpvwaenbagwdguxbn'}-auth-token`,
    session:{access_token:`${encode({alg:'none'})}.${encode({sub:buyer,aal:'aal1',exp})}.fixture`,
      user,expires_at:exp,refresh_token:'fixture'},
  })
  let requests=0
  const code='038291'
  await page.route('https://*.supabase.co/**',async route=>{
    const path=new URL(route.request().url()).pathname
    if(path==='/auth/v1/user')return route.fulfill({json:user})
    if(path.endsWith('/my_storefront_order_detail'))return route.fulfill({json:{
      id:order,number:'F18-OTP-FIXTURE',status:'out_for_delivery',created_at:'2026-12-22T15:00:00Z',items:[],
      shipping_address:{city:'Mysuru',postal_code:'570001'},subtotal_paise:10000,discount_paise:0,shipping_paise:0,tax_paise:0,
      total_paise:10000,payment_method:'cashfree',payment_status:'paid',can_cancel:false,can_request_return:false,
      tracking:{history:[],shipments:[],platform_packages:[
        {id:parcel,tracking_number:'OTP-PARCEL-1',status:'out_for_delivery',items:[]},
        {id:other,tracking_number:'OTP-PARCEL-2',status:'in_transit',items:[]},
      ]},
    }})
    if(path.endsWith('/core_hd4_customer_parcels'))return route.fulfill({
      json:[{id:parcel,reference:'OTP-PARCEL-1',next_issue_at:requests?new Date(Date.now()+60_000).toISOString():null}],
    })
    if(path.endsWith('/core_hd4_issue')){
      expect(route.request().postDataJSON()).toEqual({target:order,parcel})
      requests++
      return route.fulfill({json:{code,expires_at:new Date(Date.now()+600_000).toISOString(),
        next_issue_at:new Date(Date.now()+60_000).toISOString()}})
    }
    return route.fulfill({json:[]})
  })
  await page.setViewportSize({width:390,height:850})
  await page.goto(`/account/orders/${order}`)
  const section=page.locator('section').filter({has:page.getByRole('heading',{name:'Delivery codes'})})
  await expect(section.getByRole('heading',{name:'OTP-PARCEL-1'})).toBeVisible()
  await expect(section.getByRole('heading',{name:'OTP-PARCEL-2'})).toHaveCount(0)
  await expect(section.getByText(code,{exact:true})).toHaveCount(0)
  await section.getByRole('button',{name:'Show delivery code'}).evaluate(button=>{button.click();button.click()})
  await expect(section.getByText(code,{exact:true})).toBeVisible()
  await expect(section.getByRole('button',{name:'Generate a new code'})).toBeDisabled()
  expect(requests).toBe(1)
  expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBeLessThanOrEqual(390)
  await page.reload()
  await expect(section.getByRole('button',{name:'Generate a new code'})).toBeDisabled()
  await expect(section.getByText(code,{exact:true})).toHaveCount(0)
})

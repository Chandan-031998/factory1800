import { expect,test,type Page } from '@playwright/test'

const id=(n:number)=>`4d000000-0000-4000-8000-${String(n).padStart(12,'0')}`
const buyer=id(1)
const order={id:id(10),user_id:buyer,number:'F18-LOCAL-FIXTURE',order_number:'F18-LOCAL-FIXTURE',status:'packed',
  payment_method:'cashfree',payment_status:'paid',subtotal_paise:180000,total_paise:181000,discount_paise:0,tax_paise:0,
  shipping_paise:1000,created_at:'2026-12-21T12:00:00Z',local_delivery_required:true,
  shipping_address:{recipient_name:'Fixture Buyer',line1:'Fixture lane',city:'Mysuru',state:'Karnataka',postal_code:'570001'},
  can_request_return:false,can_cancel:false,items:[],return_items:null}
const partner={id:id(30),name:'Mysuru Local',city:'Mysuru',state:'Karnataka',charge_paise:4000,days_min:1,days_max:2,
  contact_person:'Fixture contact',phone:'9876543210',email:null,office_address:'Fixture office',tracking_website:null,
  pins:['570001','570002'],delivery_type:'local_courier',active:true,remarks:'private fixture',created_at:'2026-12-21T12:00:00Z',
  updated_at:'2026-12-21T12:00:00Z'}
const pkg=id(40)
const shipment=id(41)

async function session(page:Page,admin=false){
  const user={id:admin?id(2):buyer,email:'manual-fixture@example.test',aud:'authenticated',app_metadata:{},user_metadata:{}}
  const exp=Math.floor(Date.now()/1000)+3600
  const encode=(value:object)=>Buffer.from(JSON.stringify(value)).toString('base64url')
  await page.addInitScript(({key,auth})=>localStorage.setItem(key,JSON.stringify(auth)),{
    key:`sb-${process.env.E2E_SUPABASE_REF??'manual-fixture'}-auth-token`,
    auth:{user,access_token:`${encode({alg:'none'})}.${encode({sub:user.id,aal:admin?'aal2':'aal1',exp})}.fixture`,
      refresh_token:'fixture',expires_at:exp},
  })
  return user
}

test('Admin finds the centralized logistics group and manages a delivery partner',async({page})=>{
  const user=await session(page,true)
  let created=false
  await page.route('https://*.supabase.co/**',async route=>{
    const endpoint=new URL(route.request().url()).pathname.split('/').at(-1)
    let data:unknown=[]
    if(endpoint==='user')data=user
    if(endpoint==='get_my_roles')data=['admin']
    if(endpoint==='get_my_permissions')data=['settings.manage','orders.manage']
    if(endpoint==='core_shipping_settings')data={enabled:false,cod_enabled:false,products:[],methods:[]}
    if(endpoint==='core_historical_delivery_holds')data={forward:0,reverse:0}
    if(endpoint==='core_logistics_config'){
      const input=route.request().postDataJSON()
      if(input.action==='partner_save'){
        expect(input.details.base.pins).toEqual(['570001','570002'])
        expect(input.details.base.city).toBe('Mysuru')
        created=true
        data=partner
      }else data={}
    }
    if(endpoint==='core_delivery_partner_admin')data={count:created?1:0,rows:created?[partner]:[]}
    if(endpoint==='core_logistics_partner_document')data=[]
    if(endpoint==='core_logistics_preferences_admin')data={tracking_prefix:'F18-D-',default_packaging_paise:0}
    await route.fulfill({json:data})
  })
  await page.goto('/admin/settings')
  await expect(page.getByRole('heading',{name:'Store settings'})).toBeVisible()
  await expect(page.getByRole('heading',{name:'Delivery partners'})).toHaveCount(0)
  await expect(page.getByRole('link',{name:'Shipping Management'})).toHaveCount(0)
  await page.goto('/admin/shipping')
  await expect(page).toHaveURL(/\/admin\/logistics\/settings$/)
  await expect(page.getByRole('heading',{name:'Shipping and platform pilot'})).toBeVisible()
  await expect(page.getByRole('button',{name:'Logistics & Shipments'})).toHaveAttribute('aria-expanded','true')
  await page.getByRole('link',{name:'Delivery Partners',exact:true}).click()
  await expect(page).toHaveURL(/\/admin\/logistics\/partners$/)
  await page.getByRole('button',{name:'Add delivery partner'}).click()
  await page.getByLabel('Partner name').fill(partner.name)
  await page.getByLabel('Contact person').fill(partner.contact_person)
  await page.getByLabel('Phone',{exact:true}).fill(partner.phone)
  await page.getByLabel('Office address').fill(partner.office_address)
  await page.getByLabel('City',{exact:true}).fill(partner.city)
  await page.getByLabel('State',{exact:true}).fill(partner.state)
  await page.getByLabel('Serviceable PINs').fill(partner.pins.join(', '))
  await page.getByRole('button',{name:'Save delivery partner'}).click()
  await expect(page.getByRole('status').filter({hasText:'Delivery partner saved.'})).toBeVisible()
  await page.getByLabel('Search delivery partners').fill('570002')
  await expect(page.getByRole('row').filter({hasText:'Mysuru Local'})).toBeVisible()
})

test('Admin assigns a packed parcel, then records manual handover without a partner reference',async({page})=>{
  const user=await session(page,true)
  let assigned=false
  let milestone='created'
  const actions:string[]=[]
  const saved={id:shipment,provider:partner.name,tracking_number:'F18-D-10000001',tracking_url:null,manual_status:milestone,
    estimated_delivery_date:null,shipped_at:null,delivered_at:null}
  await page.route('https://*.supabase.co/**',async route=>{
    const endpoint=new URL(route.request().url()).pathname.split('/').at(-1)
    let data:unknown=[]
    if(endpoint==='user')data=user
    if(endpoint==='get_my_roles')data=['admin']
    if(endpoint==='get_my_permissions')data=['orders.manage','settings.manage']
    if(endpoint==='orders')data=order
    if(endpoint==='admin_storefront_orders')data={count:1,rows:[order]}
    if(endpoint==='core_delivery_partners_for_order')data=[partner]
    if(endpoint==='core_fulfilment_state')data={stage:'packed',lines:[],events:[],packages:[
      {id:pkg,package_type:'Box',grams:500,length_mm:200,width_mm:150,height_mm:50,packed_at:order.created_at,voided_at:null,
        items:[],shipment:assigned?{...saved,manual_status:milestone}:null,
        local_delivery:assigned?{partner_id:partner.id,charge_paise:4000,milestone,pickup_location:'Dispatch counter',delivery_city:'Mysuru',delivery_pin:'570001'}:null},
    ]}
    if(endpoint==='core_fulfilment_operation'){
      const input=route.request().postDataJSON()
      actions.push(input.action_name)
      if(input.action_name==='assign_delivery_partner'){
        expect(input.payload).toMatchObject({package_id:pkg,partner_id:partner.id,partner_reference:''})
        assigned=true
      }else milestone=input.payload.status
      data={shipment_id:shipment,status:milestone}
    }
    if(endpoint==='core_logistics_shipment')data={booking:null,costs:null,shipped:false,courier:false,evidence:[],exceptions:[]}
    await route.fulfill({json:data})
  })
  await page.goto('/admin/orders/'+order.id)
  await expect(page.getByRole('heading',{name:'Shipment summary'})).toBeVisible()
  await page.getByRole('link',{name:'View Shipment'}).click()
  await expect(page).toHaveURL(/\/admin\/logistics\/orders\//)
  await page.getByText('Assign delivery partner',{exact:true}).click()
  await page.getByRole('combobox',{name:'Delivery partner',exact:true}).selectOption(partner.id)
  await page.getByLabel('Pickup location').fill('Dispatch counter')
  await page.getByRole('button',{name:'Save delivery partner'}).click()
  await expect(page.getByText(/F18-D-10000001/)).toBeVisible()
  await page.getByRole('button',{name:'Record shipment update'}).click()
  await expect(page.getByText('Staff-recorded tracking · Ready for handover')).toBeVisible()
  await page.getByLabel(/Handover, delivery or exception evidence/).fill('Signed receipt at dispatch counter')
  await page.getByRole('button',{name:'Record shipment update'}).click()
  await expect(page.getByText('Staff-recorded tracking · Shipped')).toBeVisible()
  expect(actions).toEqual(['assign_delivery_partner','shipment_status','shipment_status'])
})

for(const width of [320,1440])test(`owner sees the manual parcel updates at ${width}px`,async({page})=>{
  const user=await session(page)
  await page.setViewportSize({width,height:900})
  const tracking={platform_stage:'in_transit',shipments:[],history:[],
    return_tracking:[{reference:'F18-R-FIXTURE',status:'received',updates:[{at:order.created_at,
      message:'Factory1800 verified warehouse receipt of your return.'}]}],platform_packages:[
    {id:shipment,courier:partner.name,tracking_number:'F18-D-10000001',status:'delivery_delayed',tracking_url:null,
      latest_update:'Your parcel will arrive tomorrow.',latest_update_source:'staff',updated_at:order.created_at,
      timeline:[{status:'in_transit',source:'partner',message:'Your parcel is in transit.',recorded_at:order.created_at}],items:[{product:'Fixture saree',quantity:1}]},
    {id:id(45),courier:partner.name,tracking_number:'F18-D-10000002',status:'delivered',tracking_url:null,
      delivered_at:order.created_at,items:[{product:'Fixture blouse',quantity:1}]},
  ]}
  await page.route('https://*.supabase.co/**',async route=>{
    const endpoint=new URL(route.request().url()).pathname.split('/').at(-1)
    const data=endpoint==='user'?user:endpoint==='get_my_roles'?['customer']:endpoint==='my_storefront_order_detail'?{...order,tracking}:
      endpoint==='track_my_order'?{order,...tracking}:[]
    await route.fulfill({json:data})
  })
  await page.goto('/account/orders/'+order.id)
  await expect(page.getByRole('heading',{name:'Package 1 · Delivery delayed'})).toBeVisible()
  await expect(page.getByText('Your parcel will arrive tomorrow.')).toBeVisible()
  await page.getByText('Parcel timeline',{exact:true}).click()
  await expect(page.getByText(/In transit · Delivery partner/)).toBeVisible()
  await expect(page.getByRole('heading',{name:'Package 2 · Delivered'})).toBeVisible()
  await expect(page.getByText(/Factory1800 verified warehouse receipt/)).toBeVisible()
  expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBeLessThanOrEqual(width)
  await page.goto('/track-order?number='+order.number)
  await page.getByRole('button',{name:'Track order'}).click()
  await expect(page.getByText(/Staff-recorded tracking.*F18-D-10000002/)).toBeVisible()
  await expect(page.getByText(/Factory1800 verified warehouse receipt/)).toBeVisible()
  await page.getByText('Parcel timeline',{exact:true}).click()
  await expect(page.getByText(/In transit · Delivery partner/)).toBeVisible()
})

test('warehouse previews private proof and approves the delivery in the existing logistics workspace',async({page})=>{
  const user=await session(page,true)
  let approved=false
  await page.route('https://*.supabase.co/**',async route=>{
    const endpoint=new URL(route.request().url()).pathname.split('/').at(-1)
    let data:unknown=[]
    if(endpoint==='user')data=user
    if(endpoint==='get_my_roles')data=['admin']
    if(endpoint==='get_my_permissions')data=['orders.manage']
    if(endpoint==='core_lp3_admin_cases')data={count:1,rows:[{id:shipment,kind:'proof',
      status:approved?'verified':'submitted',revision:approved?2:1,attempt:0,partner:partner.name,tracking_number:'F18-PROOF',
      order_number:order.number,order_id:order.id,package_id:pkg,is_current:!approved,updated_at:order.created_at,
      details:{method:'recipient'},history:[{operation:id(81),actor:user.id,action:'submit',occurred_at:order.created_at,
        evidence_path:`${user.id}/lp3/proof/${shipment}/${id(80)}`,request:{}}]}]}
    if(endpoint===id(80)){
      expect(route.request().postDataJSON()).toEqual({expiresIn:120})
      data={signedURL:'/object/sign/logistics-evidence/proof?token=fixture'}
    }
    if(endpoint==='core_lp3_action'){
      expect(route.request().postDataJSON()).toMatchObject({target:shipment,kind:'proof',action:'approve',version:1})
      approved=true
      data={status:'verified'}
    }
    await route.fulfill({json:data})
  })
  await page.setViewportSize({width:390,height:820})
  await page.goto('/admin/logistics/proof')
  await page.getByText('F18-PROOF · Awaiting review').click()
  await page.getByText('History and evidence',{exact:true}).click()
  await page.getByRole('button',{name:'Prepare private evidence preview'}).click()
  await expect(page.getByRole('link',{name:'Open evidence preview'})).toBeVisible()
  await page.getByRole('combobox',{name:'Decision',exact:true}).selectOption('approve')
  await page.getByLabel('Decision note').fill('Verified the photographed acknowledgement.')
  await page.getByLabel(/I verified the evidence/).check()
  await page.getByRole('button',{name:'Save decision'}).click()
  await expect(page.getByText('F18-PROOF · Verified delivered')).toBeVisible()
})

test('checkout blocks the unsupported destination and displays prepaid only',async({page})=>{
  const user=await session(page)
  const variant=id(51)
  const product=id(52)
  await page.addInitScript(({variant,product})=>localStorage.setItem('fact18-shopping',JSON.stringify({
    state:{cart:[{productId:product,variantId:variant,quantity:1}]},version:0,
  })),{variant,product})
  let paymentStarts=0
  await page.route('https://*.supabase.co/**',async route=>{
    const endpoint=new URL(route.request().url()).pathname.split('/').at(-1)
    let body:unknown=[]
    if(endpoint==='user')body=user
    if(endpoint==='get_my_roles')body=['customer']
    if(endpoint==='carts')body={id:id(53)}
    if(endpoint==='cart_items'&&route.request().method()==='GET')body=[{variant_id:variant,quantity:1}]
    if(endpoint==='product_variants')body=[{id:variant,product_id:product,attributes:{}}]
    if(endpoint==='search_catalog')body={total:1,items:[{id:product,name:'Fixture saree',slug:'fixture-saree',price:180000,
      variants:[{id:variant,available:true,price:180000}]}]}
    if(endpoint==='calculate_cart'||endpoint==='core_logistics_quote')body={subtotal_paise:180000,total_paise:181000,shipping_paise:1000,invalid_items:0,
      checkout_terms:{total_paise:181000},items:[{variant_id:variant,product_id:product,name:'Fixture saree',quantity:1,unit_price_paise:180000}]}
    if(endpoint==='core_storefront_cod_enabled')body=false
    if(endpoint==='core_delivery_checkout'){
      expect(route.request().postDataJSON()).toMatchObject({city:'Mysuru',region:'Karnataka',pin:'570099',payment:'cashfree'})
      body=false
    }
    if(endpoint==='cashfree-checkout'){
      if(route.request().postDataJSON().action==='start')paymentStarts++
      body={online:true,refunds:false}
    }
    await route.fulfill({json:body})
  })
  await page.goto('/checkout')
  await page.getByLabel('City',{exact:true}).fill('Mysuru')
  await page.getByLabel('State',{exact:true}).fill('Karnataka')
  await page.getByLabel('PIN code').fill('570099')
  await expect(page.getByRole('status').filter({hasText:'Delivery is unavailable for this city, state and PIN.'})).toBeVisible()
  await expect(page.getByRole('radio',{name:'Cash on Delivery'})).toHaveCount(0)
  await expect(page.getByRole('button',{name:'Continue to payment'})).toBeDisabled()
  expect(paymentStarts).toBe(0)
})

test('Admin reviews an LP1 application and creates an invitation for an existing partner',async({page})=>{
  const user=await session(page,true)
  const applicant={user_id:id(72),email:'applicant@example.test',name:'Fixture applicant',status:'pending_verification',
    updated_at:'2026-12-21T12:00:00Z',profile:{name:'Fixture applicant',city:'Mysuru'},documents:[]}
  const operations:string[]=[]
  page.on('dialog',dialog=>void dialog.accept())
  await page.route('https://*.supabase.co/**',async route=>{
    const endpoint=new URL(route.request().url()).pathname.split('/').at(-1)
    let data:unknown=[]
    if(endpoint==='user')data=user
    if(endpoint==='get_my_roles')data=['admin']
    if(endpoint==='get_my_permissions')data=['settings.manage']
    if(endpoint==='core_delivery_partner_admin')data={count:1,rows:[partner]}
    if(endpoint==='core_logistics_config')data={}
    if(endpoint==='core_logistics_partner_document')data=[]
    if(endpoint==='core_historical_delivery_holds')data={forward:0,reverse:0}
    if(endpoint==='core_logistics_portal_review'){
      const input=route.request().postDataJSON()
      if(input.action==='list')data={count:1,rows:[applicant]}
      if(input.action==='detail')data=applicant
      if(input.action==='status'){
        expect(input.target).toBe(applicant.user_id)
        expect(input.details.version).toBe(applicant.updated_at)
        applicant.status=input.details.status
        operations.push(applicant.status)
        data={status:applicant.status}
      }
      if(input.action==='invite'){
        expect(input.target).toBe(partner.id)
        expect(input.details.email).toBe('invited@example.test')
        operations.push('invite')
        data={id:id(73),expires_at:'2027-01-01'}
      }
    }
    await route.fulfill({json:data})
  })
  await page.goto('/admin/logistics/partners')
  await page.getByText('Logistics Portal applications',{exact:true}).click()
  await page.getByRole('button',{name:applicant.name}).click()
  await page.getByRole('button',{name:'under review',exact:true}).click()
  await page.getByRole('button',{name:'approved',exact:true}).click()
  await expect(page.getByRole('status').filter({hasText:'Application status updated.'})).toBeVisible()
  await page.getByRole('button',{name:partner.name}).click()
  await page.getByText('Invite an existing partner to the Logistics Portal',{exact:true}).click()
  await page.getByLabel('Invitation email').fill('invited@example.test')
  await page.getByRole('button',{name:'Create invitation link'}).click()
  await expect(page.getByLabel('Invitation link for the verified email')).toHaveValue(new RegExp(`/register\\?invite=${id(73)}$`))
  expect(operations).toEqual(['under_review','approved','invite'])
})

test('Admin records the payment method in the existing logistics settlement ledger',async({page})=>{
  const user=await session(page,true)
  const statement=id(383)
  let paid=false
  page.on('dialog',dialog=>void dialog.accept())
  await page.route('https://*.supabase.co/**',async route=>{
    const endpoint=new URL(route.request().url()).pathname.split('/').at(-1)
    let data:unknown=[]
    if(endpoint==='user')data=user
    if(endpoint==='get_my_roles')data=['admin']
    if(endpoint==='get_my_permissions')data=['orders.manage']
    if(endpoint==='core_logistics_read')data={rows:[],count:0,partners:[partner],cities:[]}
    if(endpoint==='core_logistics_finance'){
      const args=route.request().postDataJSON()
      if(args.action==='payment'){
        expect(args.details).toEqual({id:statement,amount_paise:12500,bank_reference:'BANK-METHOD-FIXTURE',method:'upi'})
        paid=true
        data={id:statement}
      }else data={pending:1,batches:[{id:statement,partner:partner.name,partner_id:partner.id,reference:'F18-TEST-STATEMENT',
        period_from:'2026-12-01',period_to:'2026-12-21',cycle:'weekly',status:paid?'partially_paid':'approved',
        total_paise:46000,paid_paise:paid?12500:0,payments:paid?[{reference:'BANK-METHOD-FIXTURE',amount_paise:12500}]:[]}]}
    }
    await route.fulfill({json:data})
  })
  await page.goto('/admin/logistics/settlements')
  await page.getByText(/F18-TEST-STATEMENT.*approved.*outstanding/).click()
  await page.getByLabel('Paid amount').fill('125')
  await page.getByRole('combobox',{name:'Payment method'}).selectOption('upi')
  await page.getByLabel('Payment reference').fill('BANK-METHOD-FIXTURE')
  await page.getByRole('button',{name:'Record payment'}).click()
  await expect(page.getByText(/F18-TEST-STATEMENT.*partially paid.*outstanding/)).toBeVisible()
  await expect(page.getByText(/BANK-METHOD-FIXTURE/)).toBeVisible()
})

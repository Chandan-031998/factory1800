import {expect,test} from '@playwright/test'

const order='ce000000-0000-4000-8000-000000000001'
const partner='ce000000-0000-4000-8000-000000000002'
const parcel='ce000000-0000-4000-8000-000000000003'
const shipment='ce000000-0000-4000-8000-000000000004'

for(const width of [390,1440])test(`the logistics queue stays usable at ${width}px`,async({page})=>{
  await page.setViewportSize({width,height:900})
  const actor={id:order,email:'logistics-admin@example.test',aud:'authenticated',app_metadata:{},user_metadata:{}}
  const exp=Math.floor(Date.now()/1000)+3600
  const encode=(value:object)=>Buffer.from(JSON.stringify(value)).toString('base64url')
  await page.addInitScript(({user,key,access_token,expires_at})=>localStorage.setItem(key,
    JSON.stringify({user,access_token,expires_at,refresh_token:'fixture'})),
  {user:actor,key:`sb-${process.env.E2E_SUPABASE_REF??'logistics-fixture'}-auth-token`,
    access_token:`${encode({alg:'none'})}.${encode({sub:actor.id,aal:'aal2',exp})}.fixture`,expires_at:exp})
  const filters:string[]=[]
  await page.route('https://*.supabase.co/**',async route=>{
    const endpoint=new URL(route.request().url()).pathname.split('/').at(-1)
    let result:unknown=[]
    if(endpoint==='user')result=actor
    if(endpoint==='get_my_roles')result=['admin']
    if(endpoint==='get_my_permissions')result=['orders.manage']
    if(endpoint==='core_logistics_read'){
      const query=route.request().postDataJSON()
      if(query.city)filters.push(query.city)
      if(query.assignment)filters.push(query.assignment)
      const rows=query.city==='Bengaluru'||query.assignment==='declined'?[]:[{order_id:order,order_number:'F18-E2E-LOGISTICS',customer:'Fixture buyer',
        city:'Mysuru',pin:'570001',shipment_id:shipment,package_id:parcel,tracking_number:'F18-D-FIXTURE',partner:'Fixture courier',
        partner_id:partner,partner_reference:'AWB-FIXTURE',estimated_delivery_date:'2026-12-25',shipping_paise:5000,
        charge_paise:4200,activity_at:'2026-12-22T10:00:00Z',milestone:'in_transit',
        assignment_response:'accepted',pickup_acknowledged_at:'2026-12-22T09:00:00Z'}]
      result={count:rows.length,rows,cities:['Bengaluru','Mysuru'],partners:[{id:partner,name:'Fixture courier'}]}
    }
    await route.fulfill({json:result})
  })
  await page.goto('/admin/logistics/shipments')
  await expect(page.getByRole('heading',{name:'All Shipments',exact:true})).toBeVisible()
  const table=page.getByRole('table')
  await expect(table.getByText('AWB-FIXTURE')).toBeVisible()
  await expect(table.getByRole('link',{name:'View shipment'})).toHaveAttribute('href',`/admin/logistics/orders/${order}?parcel=${parcel}`)
  await expect(table.getByText('Accepted',{exact:true})).toBeVisible()
  await expect(table.getByText(/Pickup acknowledged/)).toBeVisible()
  await page.getByLabel('Partner response').selectOption('declined')
  await expect(page.getByText('No matching shipment records.')).toBeVisible()
  expect(filters).toContain('declined')
  await page.getByLabel('Partner response').selectOption('')
  await page.getByLabel('City',{exact:true}).selectOption('Bengaluru')
  await expect(page.getByText('No matching shipment records.')).toBeVisible()
  expect(filters).toContain('Bengaluru')
  expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBeLessThanOrEqual(width+1)
  if(width<850)await page.getByRole('button',{name:'Open navigation'}).click()
  await expect(page.getByRole('button',{name:'Logistics & Shipments'})).toHaveAttribute('aria-expanded','true')
  await expect(page.getByRole('link',{name:'Delivery Partners',exact:true})).toBeVisible()
})

test('Admin configures a same-day window with the selected hub, hours, capacity and prices',async({page})=>{
  const user={id:order,email:'delivery-settings@example.test',aud:'authenticated',app_metadata:{},user_metadata:{}}
  const expires_at=Math.floor(Date.now()/1000)+3600
  const encode=(value:object)=>Buffer.from(JSON.stringify(value)).toString('base64url')
  await page.addInitScript(({key,session})=>localStorage.setItem(key,JSON.stringify(session)),{
    key:`sb-${process.env.E2E_SUPABASE_REF??'logistics-fixture'}-auth-token`,
    session:{user,expires_at,refresh_token:'fixture',access_token:`${encode({alg:'none'})}.${encode({sub:user.id,aal:'aal2',exp:expires_at})}.fixture`},
  })
  const laneId='ce000000-0000-4000-8000-000000000005'
  let saved:Record<string,unknown>|undefined
  await page.route('https://*.supabase.co/**',async route=>{
    const endpoint=new URL(route.request().url()).pathname.split('/').at(-1)
    let data:unknown=[]
    if(endpoint==='user')data=user
    if(endpoint==='get_my_roles')data=['admin']
    if(endpoint==='get_my_permissions')data=['settings.manage']
    if(endpoint==='core_hd2_admin'){
      const body=route.request().postDataJSON()
      if(body.action==='read')data={
        hubs:[{id:partner,name:'Mysuru Hub',city:'Mysuru',zone:'Central',pins:['570001'],opens_at:'08:00:00',closes_at:'18:00:00'}],
        methods:[{code:'standard',name:'Standard delivery',origin:'Mysuru Hub'}],
        lanes:saved?[{...saved,id:laneId}]:[],origins:[],riders:[],reservations:[],
      }
      if(body.action==='lane'){
        saved=body.details
        data={id:laneId}
      }
    }
    return route.fulfill({json:data})
  })
  await page.goto('/admin/logistics/same-day')
  await expect(page.getByRole('heading',{name:'Same-day Delivery',exact:true})).toBeVisible()
  await page.getByRole('combobox',{name:'Pickup hub',exact:true}).selectOption(partner)
  await page.getByRole('combobox',{name:'Shipping method and origin'}).selectOption('standard')
  await page.getByLabel('Order cutoff (India time)').fill('11:00')
  await page.getByLabel('Delivery window starts').fill('14:00')
  await page.getByLabel('Delivery window ends').fill('17:00')
  await page.getByLabel('Maximum active deliveries per window').fill('8')
  await page.getByLabel('Delivery charge (₹)',{exact:true}).fill('49.50')
  await page.getByLabel('Free delivery threshold').fill('1000')
  await page.getByLabel('Rider fee per order').fill('55')
  await page.getByLabel('Offer this window the next day').check()
  await expect(page.getByLabel('Enable this same-day window')).not.toBeChecked()
  await page.getByRole('button',{name:'Save delivery window'}).click()
  await expect(page.getByRole('status').filter({hasText:'Changes saved.'})).toBeVisible()
  expect(saved).toMatchObject({hub_id:partner,method_code:'standard',enabled:false,next_day:true,capacity:8,
    cutoff:'11:00',window_start:'14:00',window_end:'17:00',charge_paise:4950,free_threshold_paise:100000,rider_fee_paise:5500})
})

test('HD5 finance configures rider fees and holds while doorstep collection is disabled',async({page})=>{
  const user={id:order,email:'rider-finance-fixture@example.test',aud:'authenticated',app_metadata:{},user_metadata:{}}
  const expiry=Math.floor(Date.now()/1000)+3600
  const encode=(value:object)=>Buffer.from(JSON.stringify(value)).toString('base64url')
  await page.addInitScript(({key,session})=>localStorage.setItem(key,JSON.stringify(session)),{
    key:`sb-${process.env.E2E_SUPABASE_REF??'logistics-fixture'}-auth-token`,
    session:{user,expires_at:expiry,refresh_token:'fixture',access_token:`${encode({alg:'none'})}.${encode({sub:user.id,aal:'aal2',exp:expiry})}.fixture`},
  })
  let rates:Record<string,unknown>|undefined
  await page.route('https://*.supabase.co/**',async route=>{
    const endpoint=new URL(route.request().url()).pathname.split('/').at(-1)
    let data:unknown=[]
    if(endpoint==='user')data=user
    if(endpoint==='get_my_roles')data=['admin']
    if(endpoint==='get_my_permissions')data=['orders.manage']
    if(endpoint==='core_logistics_finance')data={batches:[],pending:0}
    if(endpoint==='core_logistics_read')data={partners:[{id:partner,name:'Fixture rider'}]}
    if(endpoint==='core_hd5_admin'){
      const call=route.request().postDataJSON()
      if(call.action==='rates'){
        rates=call.details
        data={partner_id:partner}
      }else data={riders:[{id:partner,name:'Fixture rider'}],rates:rates??null,collection_enabled:false,candidates:[],collections:[],
        summary:call.details.partner_id?{from:'2026-12-22',to:'2026-12-23',approved_paise:10000,paid_paise:4000,outstanding_paise:6000}:null}
    }
    return route.fulfill({json:data})
  })
  await page.goto('/admin/logistics/settlements')
  await page.getByRole('combobox',{name:'Managed rider'}).selectOption(partner)
  await expect(page.getByText('Doorstep collection is disabled.')).toBeVisible()
  await expect(page.getByRole('button',{name:'Open collection case'})).toHaveCount(0)
  await page.getByLabel('Standard delivery fee').fill('65')
  await page.getByLabel('Reverse pickup fee').fill('45.50')
  await page.getByLabel('Hold days').fill('2')
  await page.getByLabel('Require verified OTP for forward earnings').check()
  await page.getByRole('button',{name:'Save rates and holds'}).click()
  await expect(page.getByText('Finance record saved.')).toBeVisible()
  expect(rates).toEqual({partner_id:partner,delivery_paise:6500,reverse_paise:4550,hold_days:2,require_otp:true})
})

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

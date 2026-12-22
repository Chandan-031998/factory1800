import { expect, test, type Page } from '@playwright/test'

const id=(n:number)=>`2b000000-0000-4000-8000-${String(n).padStart(12,'0')}`
const order={
  id:id(10),order_number:'F18-FIXTURE-2B',email:'buyer@example.test',user_id:id(1),
  status:'confirmed',payment_status:'pending',payment_method:'cod',subtotal_paise:360000,discount_paise:0,
  shipping_paise:0,tax_paise:0,total_paise:360000,
  created_at:'2026-12-20T12:00:00Z',shipping_address:{city:'Mysuru',postal_code:'570001'},
}
const line={id:id(11),product_name:'Soft silk saree',variant_name:'Blue',quantity:2,sku:'SAR-SOFT-SILK'}
const parcels=[
  {id:id(20),status:'handed_over',courier:'Fixture Courier',tracking_number:'FIXTURE-A',
    tracking_url:'https://courier.example.test/A',items:[{product:'Soft silk saree',variant:'Blue',quantity:1}]},
  {id:id(21),status:'ready_for_handover',courier:'Fixture Courier',tracking_number:'FIXTURE-B',
    tracking_url:null,items:[{product:'Soft silk saree',variant:'Blue',quantity:1}]},
]

async function fixture(page:Page,role:'admin'|'customer',delivered=false) {
  const user={id:role==='admin'?id(2):id(1),aud:'authenticated',email:`${role}@example.test`,app_metadata:{},user_metadata:{}}
  const exp=Math.floor(Date.now()/1000)+3600
  const encode=(value:object)=>Buffer.from(JSON.stringify(value)).toString('base64url')
  await page.addInitScript(({key,session})=>localStorage.setItem(key,JSON.stringify(session)),{
    key:`sb-${process.env.E2E_SUPABASE_REF??'phase2b-fixture'}-auth-token`,
    session:{access_token:`${encode({alg:'none'})}.${encode({sub:user.id,aal:role==='admin'?'aal2':'aal1',exp})}.fixture`,
      refresh_token:'fixture',expires_at:exp,user},
  })
  let stage='confirmed'
  const requests:Record<string,unknown>[]=[]
  const operations:Array<{action_name:string;operation:string;payload:Record<string,unknown>}>=[]
  await page.route('https://*.supabase.co/**',async route=>{
    const path=new URL(route.request().url()).pathname
    const name=path.split('/').at(-1)
    const request=route.request()
    let result:unknown=[]
    if(path.endsWith('/auth/v1/user')) result=user
    else if(name==='get_my_roles') result=[role]
    else if(name==='get_my_permissions') result=role==='admin'?['orders.manage']:[]
    else if(name==='orders') {
      const current={...order,status:delivered?'delivered':stage==='confirmed'?'confirmed':'processing'}
      result=request.headers().accept?.includes('vnd.pgrst.object')?current:[current]
    } else if(name==='order_items') result=[line]
    else if(name==='admin_storefront_orders') {
      const requested=request.postDataJSON().p_stage
      const show=requested==='all'||requested===stage
      result={count:show?1:0,rows:show?[{...order,stage}]:[]}
    }
    else if(name==='core_fulfilment_state') result={stage,packages:[],events:[],lines:[
      {item_id:line.id,picked:stage==='awaiting_inspection'?2:0,active:2,cancelled:0,packed:0,dispatched:0,issue:null,qc:'pending'},
    ]}
    else if(name==='core_fulfilment_operation') {
      const operation=request.postDataJSON()
      operations.push(operation)
      if(operation.action_name==='pick'&&operations.filter(entry=>entry.action_name==='pick').length===1) {
        return route.fulfill({status:503,json:{message:'Temporary response loss'}})
      }
      stage=operation.action_name==='start'?'preparing':'awaiting_inspection'
      result={stage}
    } else if(name==='core_return_options') result=[{id:line.id,product:line.product_name,variant:'Blue',available:2}]
    else if(name==='core_request_item_return') {
      requests.push(request.postDataJSON())
      result={id:id(30),status:'requested',order_id:order.id}
    } else if(name==='track_my_order') result={order:{...order,status:'packed'},history:[],
      platform_stage:'ready_for_dispatch',platform_packages:parcels,shipments:[]}
    await route.fulfill({status:200,json:result})
  })
  return {operations,requests}
}

test('Admin filters pilot orders and preserves the operation ID on picking retry',async({page})=>{
  const {operations}=await fixture(page,'admin')
  await page.goto('/admin/orders')
  await expect(page.getByRole('heading',{name:'Orders',exact:true})).toBeVisible()
  await page.getByText(order.order_number,{exact:true}).click()
  await page.getByRole('link',{name:'View Shipment'}).click()
  await expect(page.getByRole('heading',{name:'Platform fulfilment'})).toBeVisible()
  await page.getByRole('button',{name:'Start preparation'}).click()
  await expect(page.getByRole('region',{name:'Platform fulfilment'}).getByText('Preparing',{exact:true})).toBeVisible()
  await page.getByText('Record picked units').click()
  await page.getByLabel('Verified SKU').fill(line.sku)
  await page.getByLabel('Picked quantity').fill('2')
  await page.getByRole('button',{name:'Save picking'}).click()
  await expect(page.getByRole('alert').filter({hasText:'Temporary response loss'})).toBeVisible()
  await page.getByRole('button',{name:'Save picking'}).click()
  await expect(page.getByText('Record quality inspection')).toBeVisible()
  await page.getByRole('link',{name:'View related order'}).click()
  await page.getByLabel('Filter order status').selectOption('awaiting_inspection')
  await expect(page.getByRole('table').getByText(order.order_number,{exact:true})).toBeVisible()
  expect(operations.map(entry=>entry.action_name)).toEqual(['start','pick','pick'])
  expect(operations[1].operation).toBe(operations[2].operation)
  expect(operations[2].payload).toMatchObject({item_id:line.id,sku:line.sku,quantity:2})
})

test('customer tracking renders independent parcel quantities and carrier links',async({page})=>{
  await fixture(page,'customer')
  await page.goto(`/track-order?number=${order.order_number}`)
  await page.getByRole('button',{name:'Track order'}).click()
  await expect(page.getByRole('heading',{name:'Package 1 · Shipped'})).toBeVisible()
  await expect(page.getByRole('heading',{name:'Package 2 · Ready for handover'})).toBeVisible()
  await expect(page.getByText('Soft silk saree · Blue × 1')).toHaveCount(2)
  await expect(page.getByRole('link',{name:'Open courier tracking'})).toHaveAttribute('href','https://courier.example.test/A')
  await expect(page.getByText('Staff-recorded tracking',{exact:false})).toHaveCount(2)
})


test('customer submits one eligible unit from a delivered platform order',async({page})=>{
  const {requests}=await fixture(page,'customer',true)
  await page.goto('/account')
  await page.getByRole('button',{name:'Returns',exact:true}).click()
  await page.getByLabel('Delivered order').selectOption(order.id)
  await page.getByLabel('Soft silk saree · Blue (up to 2)').fill('1')
  await page.getByLabel('Reason',{exact:true}).fill('Wrong colour')
  await page.getByRole('button',{name:'Submit request'}).click()
  await expect(page.getByText('Request submitted for review.')).toBeVisible()
  expect(requests).toMatchObject([{target:order.id,reason:'Wrong colour',items:{[line.id]:1}}])
})

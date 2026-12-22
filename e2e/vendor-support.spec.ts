import { expect,test,type Page } from '@playwright/test'

const project = process.env.E2E_SUPABASE_REF ?? 'xfrrpvwaenbagwdguxbn'
const base = '/admin/vendors/support'
const vendor = 'd5500000-0000-4000-8000-000000000001'
const ticket = 'd5500000-0000-4000-8000-000000000002'
const actor = 'd5500000-0000-4000-8000-000000000003'
const attachment = 'd5500000-0000-4000-8000-000000000004'
const user = { id:actor,aud:'authenticated',app_metadata:{},user_metadata:{},email:'admin@example.test' }
const stamp = '2026-12-18T06:00:00Z'
const image = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jPVwAAAAASUVORK5CYII=','base64')
const file = {id:attachment,filename:'proof.png',mime_type:'image/png',size_bytes:image.length}
const relatedRoutes = {
  product: '/admin/vendors/products', assignment: '/admin/vendors/assignments', order: '/admin/vendors/orders',
  quotation: '/admin/vendors/quotations', studio: '/admin/custom-studio/requests', return: '/admin/vendors/returns',
  invoice: '/admin/vendors/vendor-invoices', settlement: '/admin/vendors/settlements', category_request: '/admin/vendors/categories',
}
const record = 'd5500000-0000-4000-8000-000000000005'
const config = { categories:{general_enquiry:'General enquiry',document_verification:'Document verification'},
  priorities:['low','normal','high','urgent'], states:['open','in_progress','awaiting_vendor','resolved','closed'],
  related_types:Object.fromEntries(Object.keys(relatedRoutes).map(kind => [kind, kind === 'order' ? 'Vendor order' : kind])),attachment_max_count:4,attachment_max_bytes:5242880,attachment_mime_types:['image/png','application/pdf'] }

async function fixture(page: Page, empty = false) {
  const exp = Math.floor(Date.now()/1000)+3600
  const encode = (value: object) => Buffer.from(JSON.stringify(value)).toString('base64url')
  const session = {access_token:`${encode({alg:'none'})}.${encode({sub:actor,role:'authenticated',aal:'aal2',exp})}.fixture`,
    expires_at:exp,refresh_token:'fixture',user}
  await page.addInitScript(({key,session}) => localStorage.setItem(key,JSON.stringify(session)),{key:`sb-${project}-auth-token`,session})
  const commands: Record<string,unknown>[] = []
  const signRequests: Record<string,unknown>[] = []
  const marks: Record<string,unknown>[] = []
  let related: {kind:string;id:string;product_id?:string}|null = null
  let state = 'open'
  let revision = 1
  let subject = 'Vendor reported missing evidence'
  let description = 'The uploaded image appears to be missing.'
  let priority = 'normal'
  let unread = !empty
  let created = !empty
  const history: {id:number; created_at:string; action:string; status:string; priority:string; reason:string|null}[] = []
  const messages = empty ? [] : [{id:'message-1',body:'Can you check this evidence?',author_role:'vendor',created_at:stamp,attachments:[],legacy_attachment:false}]
  await page.route('https://*.supabase.co/**',async route => {
    const url = new URL(route.request().url())
    const path = url.pathname
    const endpoint = path.split('/').at(-1)
    let response: unknown = []
    if (path.endsWith('/auth/v1/user')) response = user
    else if (endpoint === 'get_my_roles') response = ['admin']
    else if (endpoint === 'admin_vendor_queue_count') response = 0
    else if (endpoint === 'admin_vendor_list') response = {rows:[{id:vendor,store_name:'Support Textiles',business_name:'Support Textiles'}],count:1}
    else if (endpoint === 'vendor_support_config') response = config
    else if (endpoint === 'admin_vendor_operational_list') {
      const input = route.request().postDataJSON()
      response = input.resource === 'shipping'
        ? {count:1,rows:[{id:record,vendor_id:vendor,vendor_order_id:ticket,order_number:'FUL-55',status:'pickup_requested'}]}
        : {count:1,rows:[{id:record,vendor_id:vendor,status:'resolved',created_at:stamp}]}
    } else if (endpoint === 'admin_vendor_order_detail') {
      response = {order:{id:ticket,vendor_id:vendor,order_number:'FUL-55',status:'ready_to_ship',created_at:stamp,payment_status:'paid'},
        items:[{id:actor,product_name:'Historical textile',catalog_product_id:vendor,related_assignment_id:attachment,quantity:3,unit_price:100}],
        shipments:[{id:record,status:'pickup_requested',awb_number:'SHIP-55'}],history:[],
        related:{returns:[record],invoices:[{id:attachment,reference:'SINV-55'}],settlements:[actor]}}
    } else if (endpoint === 'admin_catalog_vendor_pickup' || endpoint === 'vendor_invoice_gstin') {
      response = null
    } else if (endpoint === 'return_requests' && url.searchParams.get('id') === `eq.${attachment}`) {
      response = [{id:attachment,order_id:actor,reason:'Archived customer return',details:'Original customer case details',status:'requested'}]
    } else if (endpoint === 'orders' && url.searchParams.get('id') === `eq.${actor}`) {
      response = {payment_method:'cod'}
    } else if (endpoint === 'admin_catalog_return_cases') {
      response = [{id:record,vendor:'Support Textiles',product:'Historical textile',status:'resolved'}]
    } else if (endpoint === 'vendor_support_record_candidates') {
      const input = route.request().postDataJSON()
      response = input.supplier === vendor && input.search === 'Historical'
        ? {count:1,rows:[{id:record,label:'Historical textile',reference:'HST-05'}]} : {count:0,rows:[]}
    } else if (endpoint === 'vendor_return_record' || endpoint === 'admin_vendor_archived_record') {
      const input = route.request().postDataJSON()
      if (input.target !== record) return route.fulfill({status:403,json:{code:'42501',message:'Record unavailable'}})
      response = endpoint === 'vendor_return_record'
        ? {id:record,reference:record,status:'resolved',product_name:'Historical textile',quantity:3,vendor_order_id:ticket,order_number:'FUL-55',customer_return_id:attachment}
        : input.kind === 'assignment'
          ? {assignment_id:record,product_id:ticket,state:'ended',product_name:'Historical textile'}
          : {id:record,request_id:ticket,status:'expired'}
    } else if (endpoint === 'vendor_support_mark_read') {
      marks.push(route.request().postDataJSON())
      unread = false
      response = null
    } else if (endpoint === 'vendor_support_list') response = {count:created ? 1 : 0,summary:{total:created ? 1 : 0,open:1,
      in_progress:0,awaiting_vendor:0,resolved:0,closed:0,urgent:0,unread:unread ? 1 : 0},
      rows:created ? [{id:ticket,reference:'VST-55',vendor_id:vendor,subject,category:'general_enquiry',priority,status:state,unread,store_name:'Support Textiles',created_at:stamp,updated_at:stamp}] : []}
    else if (endpoint === 'vendor_support_detail') response = {ticket:{id:ticket,reference:'VST-55',vendor_id:vendor,subject,description,
      category:'general_enquiry',priority,status:state,revision,origin:empty ? 'admin' : 'vendor',unread,store_name:'Support Textiles',related,
      created_at:stamp,attachments:[file]},messages,history,next_before:null,actions:{reply:!['resolved','closed'].includes(state),priority:state!=='closed',
      statuses:{open:['in_progress','awaiting_vendor','resolved'],in_progress:['awaiting_vendor','resolved'],resolved:['closed','open'],closed:['open']}[state] ?? []}}
    else if (endpoint === 'vendor_support_command') {
      const input = route.request().postDataJSON()
      commands.push(input)
      if (input.operation === 'create') {
        created = true
        subject = input.body.subject
        description = input.body.description
        if (input.body.related_id) related = {kind:input.body.related_kind,id:input.body.related_id,product_id:ticket}
      } else revision += 1
      if (input.operation === 'priority') priority = input.body.priority
      if (input.operation === 'status') state = input.body.status
      if (input.operation === 'reply') messages.push({id:`message-${revision}`,body:input.body.body,author_role:'admin',created_at:stamp,attachments:[],legacy_attachment:false})
      history.unshift({id:revision,created_at:stamp,action:`vendor.support_${input.operation}`,status:state,priority,reason:input.body.reason ?? null})
      response = {id:ticket,reference:'VST-55',status:state,revision}
    } else if (path.startsWith('/storage/v1/object/vendor-support-attachments/')) response = { Key:path,Id:attachment }
    else if (endpoint === 'vendor-support-attachment') {
      const input = route.request().postDataJSON()
      signRequests.push(input)
      response = {signed_url:`https://${project}.supabase.co/fixture-support-proof?download=${input.download ? '1' : '0'}`,mime_type:'image/png',filename:'proof.png'}
    } else if (endpoint === 'fixture-support-proof') {
      return route.fulfill({contentType:'image/png',body:image,
        headers:url.searchParams.get('download') === '1' ? {'Content-Disposition':'attachment; filename="proof.png"'} : {}})
    }
    await route.fulfill({contentType:'application/json',body:JSON.stringify(response)})
  })
  return {commands,signRequests,marks}
}

test('Admin creates a vendor support ticket with scoped attachments',async ({page}) => {
  const {commands} = await fixture(page,true)
  await page.goto(base)
  await page.getByRole('link',{name:'New Ticket'}).click()
  await expect(page.getByRole('heading',{name:'New Vendor Ticket'})).toBeVisible()
  await page.getByRole('combobox',{name:'Vendor',exact:true}).selectOption(vendor)
  await page.getByLabel('Subject').fill('Confirm image availability')
  await page.getByLabel('Description').fill('Please check the uploaded image before the next review.')
  await page.getByRole('combobox',{name:'Category',exact:true}).selectOption('document_verification')
  await page.getByLabel('Supporting attachments').setInputFiles({name:'proof.png',mimeType:'image/png',buffer:image})
  await page.getByRole('button',{name:'Submit Ticket'}).click()
  await expect(page.getByRole('heading',{name:'Confirm image availability'})).toBeVisible()
  expect(commands[0]).toMatchObject({operation:'create',supplier:vendor,body:{
    subject:'Confirm image availability',category:'document_verification',attachments:[{filename:'proof.png',
      path:expect.stringMatching(new RegExp(`^${vendor}/${actor}/`))}],
  }})
})

test('Admin reads, replies, signs an attachment and resolves the ticket on mobile',async ({page}) => {
  const {commands,signRequests,marks} = await fixture(page)
  await page.setViewportSize({width:390,height:844})
  await page.goto(base)
  await page.getByRole('link',{name:'View Conversation'}).click()
  await expect(page.getByText('Can you check this evidence?')).toBeVisible()
  await expect.poll(() => marks.length).toBeGreaterThan(0)
  await page.getByRole('button',{name:'Preview proof.png'}).click()
  const preview = page.getByRole('dialog',{name:'proof.png'})
  await expect(preview.locator('img')).toHaveAttribute('src',/fixture-support-proof/)
  await preview.getByRole('button',{name:'Close preview'}).click()
  const downloaded = page.waitForEvent('download')
  await page.getByRole('button',{name:'Download proof.png'}).click()
  expect((await downloaded).suggestedFilename()).toBe('proof.png')
  await page.getByLabel('Reply',{exact:true}).fill('The evidence has been checked.')
  await page.getByRole('button',{name:'Send Reply'}).click()
  await expect(page.getByText('The evidence has been checked.')).toBeVisible()
  await page.getByRole('button',{name:'Change Ticket Status'}).click()
  const dialog = page.getByRole('dialog',{name:'Change Ticket Status'})
  await dialog.getByRole('combobox',{name:'Next status'}).selectOption('resolved')
  await dialog.getByLabel('Resolution note').fill('The approved image is visible again.')
  await dialog.getByRole('button',{name:'Save status'}).click()
  await expect(page.getByText('The approved image is visible again.')).toBeVisible()
  await expect(page.getByRole('button',{name:'Send Reply'})).toHaveCount(0)
  expect(signRequests).toEqual([{ticket_id:ticket,attachment_id:attachment,download:false},{ticket_id:ticket,attachment_id:attachment,download:true}])
  expect(commands).toMatchObject([{operation:'reply',expected_revision:1},{operation:'status',expected_revision:2,body:{status:'resolved'}}])
})


for (const [kind, destination] of Object.entries(relatedRoutes)) {
  test(`Admin selects and links an exact ${kind} record`, async ({page}) => {
    const {commands} = await fixture(page,true)
    await page.goto(base + '/new')
    await page.getByRole('combobox',{name:'Vendor',exact:true}).selectOption(vendor)
    await page.getByLabel('Subject').fill('Historical record question')
    await page.getByLabel('Description').fill('Please review the original record.')
    await page.getByRole('combobox',{name:'Category',exact:true}).selectOption('general_enquiry')
    await page.getByLabel('Related business record').selectOption(kind)
    await page.getByRole('searchbox',{name:'Find related record'}).fill('Historical')
    await page.getByRole('combobox',{name:'Record',exact:true}).selectOption(record)
    await page.getByRole('button',{name:'Submit Ticket'}).click()
    const link = page.getByRole('link',{name:config.related_types[kind],exact:true})
    await expect(link).toHaveAttribute('href',`${destination}/${record}`)
    expect(commands[0]).toMatchObject({supplier:vendor,body:{related_kind:kind,related_id:record}})
    if (kind === 'return' || kind === 'assignment') {
      await link.click()
      await expect(page.getByText('Historical textile')).toBeVisible()
      if (kind === 'return') {
        await expect(page.getByRole('link',{name:'Vendor fulfilment FUL-55'})).toHaveAttribute('href',`/admin/vendors/orders/${ticket}`)
        await expect(page.getByRole('link',{name:'Customer return request'})).toHaveAttribute('href',`/admin/returns?selected=${attachment}`)
      } else {
        await expect(page.getByRole('link',{name:'Curated product'})).toHaveAttribute('href',`/admin/products/${ticket}/edit`)
        await expect(page.getByRole('link',{name:'Manage product assignments'})).toHaveCount(0)
      }
    }
  })
}

test('Legacy quotation stays in its archive and unavailable return IDs stay generic', async ({page}) => {
  await fixture(page)
  await page.goto(`/admin/vendors/quotations/legacy/${record}`)
  await expect(page.getByRole('heading',{name:'Legacy custom-request quotation'})).toBeVisible()
  await expect(page.getByText(record,{exact:true})).toBeVisible()
  await expect(page.getByRole('link',{name:'Back to list'})).toHaveAttribute('href','/admin/vendors/quotations/legacy')
  await page.goto(`/admin/vendors/returns/${ticket}`)
  await expect(page.getByRole('alert')).toContainText('This record is unavailable.')
})


test('Return list opens exact case and resolves customer return outside the list', async ({page}) => {
  await fixture(page)
  await page.goto('/admin/vendors/returns?page=2')
  await page.getByRole('link',{name:'View details'}).click()
  await expect(page).toHaveURL(`/admin/vendors/returns/${record}`)
  await page.getByRole('link',{name:'Customer return request'}).click()
  await expect(page.getByText('Original customer case details')).toBeVisible()
  await expect(page.getByRole('link',{name:'Vendor case'})).toHaveAttribute('href',`/admin/vendors/returns/${record}`)
})

test('Shipping opens the exact shipment on the Vendor fulfilment and preserves related IDs', async ({page}) => {
  await fixture(page)
  await page.goto('/admin/vendors/shipping')
  await page.getByRole('link',{name:'Manage shipment'}).click()
  await expect(page).toHaveURL(`/admin/vendors/orders/${ticket}#shipment-${record}`)
  await expect(page.getByRole('row',{name:/SHIP-55/})).toBeFocused()
  await expect(page.getByRole('link',{name:'Catalogue assignment'})).toHaveAttribute('href',`/admin/vendors/assignments/${attachment}`)
  await expect(page.getByRole('link',{name:'Supplier invoice SINV-55'})).toHaveAttribute('href',`/admin/vendors/vendor-invoices/${attachment}`)
  await expect(page.getByRole('link',{name:`Settlement ${actor}`})).toHaveAttribute('href',`/admin/vendors/settlements/${actor}`)
})

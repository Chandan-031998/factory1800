import { expect, test, type Page } from '@playwright/test'

const id = (suffix: number) => `00000000-0000-4000-8000-${String(suffix).padStart(12,'0')}`
const vendorId = id(401), assignmentId = id(402), requestId = id(403)
const reference = 'F18-CUS-000403'
const assignmentUrl = `/seller/custom-orders/new/${assignmentId}?vendor=${vendorId}`

async function mockSession(page: Page, membership: boolean) {
  const user = { id: id(404), aud: 'authenticated', role: 'authenticated', email: 'maker@example.test',
    app_metadata: {}, user_metadata: {}, created_at: '2026-12-12T00:00:00Z' }
  const exp = Math.floor(Date.now()/1000) + 3600
  const encode = (value: object) => Buffer.from(JSON.stringify(value)).toString('base64url')
  await page.addInitScript(({ key, session }) => localStorage.setItem(key, JSON.stringify(session)), {
    key: `sb-${process.env.E2E_SUPABASE_REF ?? 'xfrrpvwaenbagwdguxbn'}-auth-token`,
    session: { access_token: `${encode({alg:'none'})}.${encode({sub:user.id,role:'authenticated',aal:'aal1',exp})}.signature`,
      refresh_token: 'fixture', token_type: 'bearer', expires_at: exp, expires_in: 3600, user },
  })
  const operations: string[] = []
  let stage = 'invited'
  let bids: object[] = []
  await page.route('https://*.supabase.co/**', async route => {
    const { pathname } = new URL(route.request().url())
    let body: unknown = []
    if (pathname.endsWith('/auth/v1/user')) body = user
    else if (pathname.endsWith('/rpc/studio_vendor_accounts')) body = membership ? [{id:vendorId,name:'Watch Atelier',role:'owner'}] : []
    else if (pathname.endsWith('/rpc/studio_vendor_portal')) {
      expect(membership).toBeTruthy()
      expect(route.request().postDataJSON().target).toBe(vendorId)
      body = {capabilities:null,categories:[],assignments:[{
        id:assignmentId,request_id:requestId,vendor_id:vendorId,vendor_name:'Watch Atelier',status:stage,
        instructions:'Use a brushed steel case.',quote_deadline:'2099-12-31',files:[],quotes:bids,production:null,
        request:{reference,product_name:'Custom watch',category:'Accessories',quantity:8,closed:false},
      }]}
    } else if (pathname.endsWith('/rpc/studio_assignment_action')) {
      const {target,operation,payload} = route.request().postDataJSON()
      operations.push(operation)
      expect(target).toBe(requestId)
      expect(payload.assignment_id).toBe(assignmentId)
      if (operation === 'accept') stage = 'accepted'
      if (operation === 'quote') {
        expect(payload).toMatchObject({ manufacturing_paise: 250000, material_paise: 75000, customisation_paise: 25000,
          production_days: 10, minimum_quantity: 2, valid_until: '2099-12-31', note:'Includes sample finishing.' })
        stage = 'quoted'
        bids = [{id:id(405),version:1,items:{manufacturing:250000,material:75000,customisation:25000},
          total_paise:350000,production_days:10,valid_until:payload.valid_until,terms:payload.note}]
      }
      body = {id:assignmentId}
    } else if (pathname.endsWith('/customisation_requests')) {
      const url = new URL(route.request().url())
      expect(url.searchParams.get('reference')).toBe(`eq.${reference}`)
      body = [{id:requestId}]
    } else if (pathname.endsWith('/rpc/studio_customer_shipping')) {
      expect(route.request().postDataJSON().target).toBe(requestId)
      body = {stage:'shipped',planned_delivery_date:'2099-12-31',shipment:{courier:'Factory Courier',
        tracking_number:'TRACK403',tracking_url:'https://courier.example.test/TRACK403'}}
    }
    await route.fulfill({json:body})
  })
  return operations
}

test('a vendor accepts an invitation and submits a private manufacturing quote', async ({page}) => {
  const operations = await mockSession(page,true)
  await page.goto('/seller/custom-orders/new')
  await page.getByRole('link',{name:reference}).click()
  await expect(page.getByText('Use a brushed steel case.')).toBeVisible()
  await page.getByRole('button',{name:'Accept quotation request'}).click()
  await page.getByRole('button',{name:'Submit vendor quote'}).click()
  await page.getByLabel('Manufacturing cost').fill('2500')
  await page.getByLabel('Material cost').fill('750')
  await page.getByLabel('Customisation cost').fill('250')
  await page.getByLabel('Production days').fill('10')
  await page.getByLabel('Minimum quantity').fill('2')
  await page.getByLabel('Quotation valid until').fill('2099-12-31')
  await page.getByLabel('Manufacturing terms').fill('Includes sample finishing.')
  await page.getByRole('button',{name:'Send vendor quotation'}).click()
  await expect(page.getByRole('heading',{name:'Your quotation history'})).toBeVisible()
  await expect(page.getByText(/Version 1/)).toContainText('3,500')
  expect(operations).toEqual(['accept','quote'])
})

test('a signed-in customer without vendor membership cannot open a vendor assignment', async ({page}) => {
  await mockSession(page,false)
  await page.goto(assignmentUrl)
  await expect(page.getByRole('heading',{name:'Approved vendor membership required'})).toBeVisible()
  await expect(page.getByText('Use a brushed steel case.')).toHaveCount(0)
})

test('the existing tracker accepts a Studio reference and shows the shipment', async ({page}) => {
  await mockSession(page,false)
  await page.goto(`/track-order?number=${reference}`)
  await page.getByRole('button',{name:'Track order'}).click()
  await expect(page.getByText('TRACK403',{exact:true})).toBeVisible()
  await expect(page.getByRole('link',{name:'Track shipment'})).toHaveAttribute('href','https://courier.example.test/TRACK403')
})

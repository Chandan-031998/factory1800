import { expect, test, type Page } from '@playwright/test'
import type { VendorDashboard } from '../src/services/vendorAdmin'

const ref = process.env.E2E_SUPABASE_REF ?? 'xfrrpvwaenbagwdguxbn'
const id = '00000000-0000-4000-8000-000000000001'
const base = '/admin/vendors'
const stamp = '2026-12-18T09:00:00Z'
const summary = {
  eligible_paise: '23456', awaiting_paise: '10001', processing_paise: '0', confirmed_paise: '19003',
  outstanding_paise: '39904', disputed_paise: '29903', deductions_paise: '1', historical_confirmations: 1,
}
const datasetRows = ['submitted', 'under_review', 'draft'].map((approval_status, index) => ({
  id: `00000000-0000-4000-8000-00000000001${index}`, name: ['Submitted silk', 'Silk under review', 'Draft linen'][index],
  vendor_id: id, store_name: 'Dataset vendor', sku: `SKU-${index}`, category_name: 'Textiles',
  approval_status, submitted_at: stamp, updated_at: stamp, available_quantity: 1, low_stock_threshold: 0,
  vendor_price: 100, media: { state:'no_media' }, variants: {total:0,in_stock:0,available_units:0},
}))
const settlementRows = ['pending', 'disputed', 'completed'].map((status, index) => ({
  id: `00000000-0000-4000-8000-00000000002${index}`, status, vendor_id: id,
  vendor_name: ['Pending vendor', 'Disputed vendor', 'Completed vendor'][index],
  cycle_start: '2026-12-01', cycle_end: '2026-12-10', payable_paise: '10001', confirmed_paise: null, payment_reference: null,
}))

async function fixture(page: Page) {
  const requests: { rpc: string; body: Record<string, string> }[] = []
  const user = { id, email: 'dashboard@example.test', aud:'authenticated', role:'authenticated', app_metadata:{}, user_metadata:{} }
  const exp = Math.floor(Date.now()/1000)+3600
  const part = (data: object) => Buffer.from(JSON.stringify(data)).toString('base64url')
  const session = {
    access_token: `${part({alg:'none'})}.${part({sub:id,role:'authenticated',aal:'aal2',exp})}.fixture`,
    refresh_token:'fixture', token_type:'bearer', expires_at:exp, expires_in:3600, user,
  }
  await page.addInitScript(({ key, value }) => localStorage.setItem(key,JSON.stringify(value)),{key:`sb-${ref}-auth-token`,value:session})
  await page.route('https://*.supabase.co/**',async route=>{
    const path = new URL(route.request().url()).pathname
    const rpc = path.split('/').at(-1) ?? ''
    const body = route.request().method()==='POST' ? route.request().postDataJSON() as Record<string,string> : {}
    if (path.includes('/rpc/')) requests.push({rpc,body})
    let result: unknown = []
    if (path.endsWith('/auth/v1/user')) result = user
    if (rpc==='get_my_roles') result = ['admin']
    if (rpc==='admin_vendor_queue_count') result = 2
    if (rpc==='admin_vendor_list') result = {count:0,rows:[],business_types:[]}
    if (rpc==='admin_vendor_dashboard') {
      const dashboard: VendorDashboard = {
        as_of:stamp,start_day:body.start_day,end_day:body.end_day,
        current:{
          vendor_statuses:{approved:3,pending_verification:2},approval_queue:{pending_verification:2,under_review:0},
          datasets:{submitted:1,under_review:1},assignments:{active:3,pending_confirmation:0,price_proposals:1,unavailable_variants:2},
          fulfilments:{new:3,preparing:2,ready_for_pickup:1},shipping:{scheduled:1,collected_for_inspection:0,in_transit:1},
          open_returns:1,released_studio_work:0,category_review:0,quote_admin_response:1,quote_vendor_response:2,invoice_review:1,
          support_open:1,settlement_pending:1,settlement_disputed:1,
        },
        period:{
          registrations:body.start_day==='2026-12-01'?1:2,fulfilments_created:1,deliveries_completed:0,returns_opened:0,
          retail_receipts_paise:'12345',supplier_line_value_paise:'5432',recorded_earnings_paise:'10000000000019910',
          authorized_adjustments_paise:'-1',approved_invoice_claims_paise:'16440',payments_recorded_paise:null,payment_confirmations:0,
        },
        settlements:{...summary,payable_paise:'58907'},registrations_by_day:[],activity:[],
      }
      result = dashboard
    }
    if (rpc==='admin_vendor_dataset_list') {
      const statuses = body.review_status === 'pending_review' ? ['submitted','under_review'] : [body.review_status]
      const rows = datasetRows.filter(row=>!body.review_status || statuses.includes(row.approval_status))
      result = {count:rows.length,rows,vendors:[],categories:[]}
    }
    if (rpc==='catalog_settlement_list') {
      const rows = settlementRows.filter(row=>!body.state || row.status===body.state)
      result = {count:rows.length,rows,summary}
    }
    await route.fulfill({status:200,contentType:'application/json',headers:{'Content-Range':'*/0'},body:JSON.stringify(result)})
  })
  return requests
}

for (const entry of [
  {link:'Submitted datasets',filter:'submitted',present:['Submitted silk'],absent:['Silk under review','Draft linen']},
  {link:'Datasets under review',filter:'under_review',present:['Silk under review'],absent:['Submitted silk','Draft linen']},
  {link:'Datasets pending review',filter:'pending_review',present:['Silk under review','Submitted silk'],absent:['Draft linen']},
]) {
  test(`dashboard opens the ${entry.filter} dataset queue with matching rows`,async({page})=>{
    const requests = await fixture(page)
    await page.goto(`${base}/dashboard`)
    await page.getByRole('link',{name:entry.link,exact:true}).click()
    await expect(page).toHaveURL(new RegExp(`/products\\?status=${entry.filter}$`))
    for (const name of entry.present) await expect(page.getByText(name,{exact:true})).toBeVisible()
    for (const name of entry.absent) await expect(page.getByText(name,{exact:true})).toHaveCount(0)
    expect(requests.find(request=>request.rpc==='admin_vendor_dataset_list')?.body).toMatchObject({review_status:entry.filter,q:''})
  })
}

for (const entry of [
  {link:'Pending settlements',filter:'pending',present:'Pending vendor',absent:'Disputed vendor'},
  {link:'Disputed settlements',filter:'disputed',present:'Disputed vendor',absent:'Pending vendor'},
]) {
  test(`dashboard opens the ${entry.filter} settlement queue with matching rows`,async({page})=>{
    const requests = await fixture(page)
    await page.goto(`${base}/dashboard`)
    await page.getByRole('link',{name:entry.link,exact:true}).click()
    await expect(page).toHaveURL(new RegExp(`/settlements\\?status=${entry.filter}$`))
    await expect(page.getByText(entry.present,{exact:true})).toBeVisible()
    await expect(page.getByText(entry.absent,{exact:true})).toHaveCount(0)
    await expect(page.getByText('Completed vendor',{exact:true})).toHaveCount(0)
    expect(requests.find(request=>request.rpc==='catalog_settlement_list')?.body).toMatchObject({state:entry.filter,order_search:'',settlement_search:''})
  })
}

test('dashboard uses calendar dates, separates as-of counts and shows exact and unavailable money',async({page})=>{
  const requests = await fixture(page)
  await page.setViewportSize({width:390,height:844})
  await page.goto(`${base}/dashboard`)
  const current = page.getByRole('region',{name:'Current operations'})
  const period = page.getByRole('region',{name:'Activity in selected dates'})
  await expect(current.getByText('Awaiting acceptance',{exact:true})).toBeVisible()
  await expect(period.getByText('₹10,00,00,00,00,00,199.10',{exact:true})).toBeVisible()
  await expect(period.getByText('Unavailable',{exact:true})).toBeVisible()
  await expect(current.getByText('₹399.04',{exact:true})).toBeVisible()
  await page.getByLabel('From',{exact:true}).fill('2026-12-01')
  await page.getByLabel('To',{exact:true}).fill('2026-12-02')
  await expect(period.getByRole('link',{name:'New vendor registrations'})).toHaveAttribute('href',`${base}?from=2026-12-01&to=2026-12-02`)
  expect(requests.some(request=>request.rpc==='admin_vendor_dashboard'&&request.body.start_day==='2026-12-01'
    &&request.body.end_day==='2026-12-02')).toBe(true)
  expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBeLessThanOrEqual(390)
})

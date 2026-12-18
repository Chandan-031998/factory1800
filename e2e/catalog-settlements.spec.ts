import { expect, test, type Page } from '@playwright/test'

const project = process.env.E2E_SUPABASE_REF ?? 'xfrrpvwaenbagwdguxbn'
const base = '/admin/vendors/settlements'
const vendor = 'd5400000-0000-4000-8000-000000000001'
const order = 'd5400000-0000-4000-8000-000000000002'
const settlement = 'd5400000-0000-4000-8000-000000000003'
const invoice = 'd5400000-0000-4000-8000-000000000004'
const actor = 'd5400000-0000-4000-8000-000000000005'
const user = { id:actor,aud:'authenticated',app_metadata:{},user_metadata:{},email:'admin@example.test' }
const row = { id:settlement,vendor_id:vendor,vendor_name:'Settlement Textiles',cycle_start:'2026-12-11',cycle_end:'2026-12-15',
  payable_paise:'19985',payment_reference:null,confirmed_paise:null }
const claim = { id:invoice, reference:'SINV-54', version:2, supplier_number:'BILL-054', total_paise:20010,
  covered_agreed_paise:20010,matching_line_paise:20010,covered_lines:1,invoice_lines:1 }

async function fixture(page: Page, initial = 'pending') {
  const exp = Math.floor(Date.now() / 1000) + 3600
  const encode = (value: object) => Buffer.from(JSON.stringify(value)).toString('base64url')
  const session = { access_token:`${encode({alg:'none'})}.${encode({sub:actor,role:'authenticated',aal:'aal2',exp})}.fixture`,
    refresh_token:'fixture',expires_at:exp,user }
  await page.addInitScript(({key,session}) => localStorage.setItem(key,JSON.stringify(session)),{key:`sb-${project}-auth-token`,session})
  let state = initial
  let revision = 0
  const commands: Record<string, unknown>[] = []
  await page.route('https://*.supabase.co/**', async route => {
    const path = new URL(route.request().url()).pathname
    const name = path.split('/').at(-1)
    let data: unknown = []
    if (path.endsWith('/auth/v1/user')) data = user
    else if (name === 'get_my_roles') data = ['admin']
    else if (name === 'admin_vendor_queue_count') data = 0
    else if (name === 'admin_vendor_list') data = {rows:[{id:vendor,business_name:'Settlement Textiles'}],count:1}
    else if (name === 'catalog_settlement_list') data = {count:1,rows:[{...row,status:state}],summary:{
      eligible_paise:'20010',awaiting_paise:'19985',processing_paise:'0',confirmed_paise:'0',outstanding_paise:'19985',
      disputed_paise:'0',deductions_paise:'25',historical_confirmations:0,
    }}
    else if (name === 'catalog_settlement_preview') data = {count:1,gross_paise:'20010',preview_token:'source-token',rows:[{
      order_id:order,order_reference:'FUL-54',customer_order_reference:'ORDER-54',delivered_at:'2026-12-14T12:30:00Z',
      gross_paise:20010,items:[{item_id:order,name:'Printed saree',quantity:2,unit_paise:10005}],invoices:[claim],
    }]}
    else if (name === 'catalog_settlement_statement') data = {
      ...row,status:state,revision,reference:settlement,currency:'INR',gross_paise:'20010',deductions_paise:'25',company:{business_name:'Factory1800 Test'},
      remaining_paise:state === 'completed' ? '0' : '19985',confirmed_paise:state === 'completed' ? '19985' : null,
      payment_date:state === 'completed' ? '2026-12-18' : null,payment_reference:state === 'completed' ? 'UTR-054-100' : null,
      allowed_actions:state === 'pending' ? ['processing','reconcile'] : state === 'processing' ? ['payment','reconcile'] : ['reconcile'],
      invoices:[claim],history:[],lines:[{id:order,order_reference:'FUL-54',customer_order_reference:'ORDER-54',type:'earning',items:[
        {item_id:order,name:'Printed saree',quantity:2,unit_paise:10005},
      ],amount_paise:'20010'}],
    }
    else if (name === 'catalog_settlement_command') {
      const command = route.request().postDataJSON()
      commands.push(command)
      if (command.operation === 'processing') state = 'processing'
      if (command.operation === 'payment') state = 'completed'
      revision += 1
      data = {id:settlement,status:state,revision}
    }
    await route.fulfill({contentType:'application/json',body:JSON.stringify(data)})
  })
  return commands
}

test('Admin selects fulfilments, previews an exact deduction and creates the settlement', async ({page}) => {
  const commands = await fixture(page)
  await page.goto(base)
  await expect(page.getByText('Outstanding payable', {exact:true})).toBeVisible()
  await page.getByRole('link',{name:'Create Settlement'}).click()
  await expect(page.getByRole('heading',{name:'Create Settlement',exact:true})).toBeVisible()
  await page.getByRole('combobox',{name:'Vendor',exact:true}).selectOption(vendor)
  await page.getByLabel('Period start').fill('2026-12-11')
  await page.getByLabel('Period end').fill('2026-12-15')
  await page.getByLabel('Select FUL-54').check()
  await page.getByRole('button',{name:'Preview Settlement (1)'}).click()
  await page.getByLabel('Authorized deduction (INR)').fill('0.25')
  await page.getByLabel('Authorization or liability reference').fill('Authorized customer return adjustment')
  await expect(page.getByText('₹199.85',{exact:true})).toBeVisible()
  await page.getByRole('button',{name:'Confirm settlement creation'}).click()
  await page.getByRole('dialog').getByRole('button',{name:'Create Settlement'}).click()
  await expect(page).toHaveURL(`${base}/${settlement}`)
  expect(commands[0]).toMatchObject({operation:'create',supplier:vendor,body:{orders:[order],preview_token:'source-token',adjustment_paise:-25}})
})

test('Admin records a full verified bank payment and downloads private payment advice', async ({page}) => {
  const commands = await fixture(page,'processing')
  await page.setViewportSize({width:390,height:844})
  await page.goto(`${base}/${settlement}`)
  await page.getByRole('button',{name:'Reconcile Supplier Invoice'}).click()
  const reconcile = page.getByRole('dialog')
  await reconcile.getByRole('combobox',{name:'Approved supplier invoice'}).selectOption(invoice)
  await reconcile.getByLabel('Reason').fill('Verified agreed line matches the supplier invoice')
  await reconcile.getByRole('button',{name:'Reconcile Supplier Invoice'}).click()
  await page.getByRole('button',{name:'Record Payment'}).click()
  const payment = page.getByRole('dialog')
  await expect(payment.getByRole('button',{name:'Confirm recorded payment'})).toBeDisabled()
  await payment.getByLabel('Payment date').fill('2026-12-18')
  await payment.getByLabel('Bank reference or UTR').fill('UTR-054-100')
  await payment.getByLabel('I verified the full payment was completed externally.').check()
  await payment.getByLabel('Actual payment amount').fill('199.84')
  await payment.getByRole('button',{name:'Confirm recorded payment'}).click()
  await expect(payment.getByRole('alert')).toContainText('exact full payable')
  await payment.getByLabel('Actual payment amount').fill('199.85')
  await payment.getByRole('button',{name:'Confirm recorded payment'}).click()
  await page.getByRole('link',{name:'Payment Advice'}).click()
  const download = page.waitForEvent('download')
  await page.getByRole('button',{name:'Download Payment Advice'}).click()
  expect((await download).suggestedFilename()).toContain('payment-advice-')
  expect(commands).toMatchObject([{operation:'reconcile',body:{invoice_id:invoice}},
    {operation:'payment',body:{amount_paise:19985,confirmed:true,payment_reference:'UTR-054-100'}}])
})

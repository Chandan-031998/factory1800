import { expect, test, type Page } from '@playwright/test'

const requestId = '00000000-0000-4000-8000-000000000090'
const quoteId = '00000000-0000-4000-8000-000000000091'
const designId = '00000000-0000-4000-8000-000000000092'
const fileId = '00000000-0000-4000-8000-000000000093'
const categoryId = '00000000-0000-4000-8000-000000000094'
const customerId = '00000000-0000-4000-8000-000000000095'
const adminId = '00000000-0000-4000-8000-000000000096'
const now = '2026-12-12T12:00:00Z'
const prefix = '/admin/custom-studio'
const category = { id: categoryId, label: 'Wedding apparel', slug: 'wedding-apparel', subcategories: [], sort_order: 1, is_active: true, minimum_quantity: 1 }
const request = {
  id: requestId, customer_id: customerId, reference: 'F18-CUS-000090', product_name: 'Wedding blouse', contact_name: 'Studio Customer',
  contact_email: 'fixture@example.test', contact_phone: '9000000000', category_label: 'Wedding apparel', quantity: 1,
  status: 'submitted', submitted_at: now, created_at: now, draft: {}, design_specifications: {},
  customisation_attachments: [], customisation_responses: [], customer_measurements: null, customisation_status_history: [],
}
const baseQuote = {
  id: quoteId, request_id: requestId, number: 'F18-Q-000090-V1', version: 1, status: 'draft', updated_at: now, quotation_date: '2026-12-12',
  valid_until: '2099-12-31', production_days: 14, tax_bps: 0, advance_bps: 5000, subtotal_paise: 125000, total_paise: 125000,
  discount_paise: 0, tax_paise: 0, advance_paise: 62500, remaining_paise: 62500, terms: 'Confirm final design before production',
  product_name: request.product_name, customer_name: request.contact_name, request_reference: request.reference, sent_at: null as string|null,
  items: [{ component: 'base', description: 'Wedding blouse', quantity: 1, unit_price_paise: 125000, line_total_paise: 125000 }],
}

function fixture() {
  let status = 'submitted'
  let quote: (typeof baseQuote & { internal_total_paise?: number }) | null = null
  let design: { id: string; version: number; description: string; status: string; sent_at: string | null;
    files: Array<Record<string, unknown>>; approval: unknown } | null = null
  let production: { status: string; payment_reference: string } | null = null
  let published: unknown = []
  let draft: unknown = null
  const calls: string[] = []
  async function attach(page: Page, admin: boolean, commerce = false) {
    const encode = (value: object) => Buffer.from(JSON.stringify(value)).toString('base64url')
    const exp = Math.floor(Date.now()/1000)+3600
    const user = { id: admin?adminId:customerId, aud:'authenticated', role:'authenticated', email:request.contact_email,
      app_metadata:{},user_metadata:{},created_at:now }
    await page.addInitScript(({key,session})=>localStorage.setItem(key,JSON.stringify(session)), {
      key:`sb-${process.env.E2E_SUPABASE_REF??'xfrrpvwaenbagwdguxbn'}-auth-token`,
      session:{access_token:`${encode({alg:'none'})}.${encode({sub:user.id,role:'authenticated',aal:admin?'aal2':'aal1',exp})}.signature`,
        refresh_token:'fixture',token_type:'bearer',expires_at:exp,expires_in:3600,user},
    })
    await page.route('https://*.supabase.co/**', async (route) => {
      const {pathname:path}=new URL(route.request().url())
      let body: unknown = []
      if(path.endsWith('/auth/v1/user'))body=user
      else if(path.endsWith('/rpc/get_my_roles'))body=admin?['admin']:[]
      else if(path.endsWith('/rpc/customisation_admin_overview'))body={
        metrics:{total_requests:1,new_requests:1,under_review:0,pending_quotations:0,accepted_quotations:0,pending_design_approvals:0,
          confirmed_orders:0,in_production:0,completed_orders:0,cancelled_orders:0,accepted_value:0,acceptance_rate:0},
        trends:[{label:'Dec 2026',value:1}],demand:[{label:'Wedding apparel',value:1}],recent:[{...request,status}],actions:[{...request,status}],
      }
      else if(commerce&&path.endsWith('/rpc/studio_commerce_detail'))body={
        request_reference:request.reference,order_reference:null,quote_id:quoteId,status:'awaiting_payment',ready_to_pay:true,can_cancel:true,
        total_paise:125000,tax_paise:0,advance_paise:62500,advance_received_paise:0,collected_paise:0,refunded_paise:0,balance_paise:125000,
        payments:[],service:[],timeline:[{step:'Design approved',at:now}],
      }
      else if(commerce&&path.endsWith('/functions/v1/studio-payments')){
        calls.push(route.request().postDataJSON().action)
        body={enabled:false}
      }
      else if(commerce&&path.endsWith('/rpc/studio_financial_report')){
        const filters=route.request().postDataJSON()
        calls.push(filters.report_group)
        body=[{label:'Wedding apparel',order_value:125000,collected:125000,outstanding:0,discounts:0,refunds:0,revenue:125000,
          vendor_cost:0,manufacturing:40000,materials:0,packaging:0,shipping:0,other:0,vendor_payable:0,unpaid_vendor:0,
          vendor_paid:0,gross_profit:85000,margin_pct:68}]
      }
      else if(path.endsWith('/rpc/customisation_admin_requests'))body={total:1,rows:[{...request,status}]}
      else if(path.endsWith('/customisation_requests'))body={...request,status}
      else if(path.endsWith('/customisation_categories'))body=[category]
      else if(path.endsWith('/customisation_settings'))body={id:'settings',default_advance_bps:5000,quotation_valid_days:14,default_quotation_terms:''}
      else if(path.endsWith('/rpc/customisation_configuration'))body={enabled:true,maxQuantity:100,maxAttachments:10,categories:[]}
      else if(path.endsWith('/rpc/customisation_admin_form'))body={published,draft}
      else if(path.endsWith('/rpc/customisation_admin_save_form')){
        const {fields,publish}=route.request().postDataJSON()
        if(publish){published=fields;draft=null}else draft=fields
        calls.push(publish?'form_publish':'form_draft')
        body=null
      }
      else if(path.endsWith('/rpc/customisation_workflow_detail')){
        body={quotes:quote&&(admin||quote.sent_at)?[admin?{...quote,internal_total_paise:40000,
          items:quote.items.map(item=>({...item,unit_internal_paise:40000}))}:quote]:[],
          designs:design&&(admin||design.sent_at)?[design]:[],messages:[],notes:[],events:[],production}
      }
      else if(path.endsWith('/rpc/customisation_workflow_action')){
        const {operation,payload}=route.request().postDataJSON()
        calls.push(operation)
        let id: string|null=null
        switch(operation){
          case 'review':status='under_review';break
          case 'save_quote':quote={...baseQuote,items:baseQuote.items.map(item=>({...item,description:payload.items[0].description}))};status='quotation_prepared';id=quoteId;break
          case 'send_quote':quote={...quote!,status:'sent',sent_at:now};status='quotation_sent';id=quoteId;break
          case 'accept_quote':quote={...quote!,status:'accepted'};status='quotation_accepted';break
          case 'save_design':design={id:designId,version:1,description:payload.description,status:'draft',sent_at:null,files:[],approval:null}
            status='design_preparation';id=designId;break
          case 'file_reserve': {
            const file={id:fileId,object_path:`${requestId}/${fileId}`,filename:payload.filename,mime_type:payload.mime,byte_size:payload.bytes,uploaded:true}
            design?.files.push(file)
            return route.fulfill({json:file})
          }
          case 'send_design':design={...design!,status:'sent',sent_at:now};status='awaiting_design_approval';break
          case 'approve_design':design={...design!,status:'approved',approval:{decision:'approved',decided_at:now}};status='design_approved';break
          case 'confirm_payment':production={status:'confirmed',payment_reference:payload.payment_reference};status='confirmed';break
          case 'start_production':production={...production!,status:'in_production'};status='in_production';break
        }
        body={id,status}
      } else if(path.includes('/object/sign/customisation-workflow/'))body={signedURL:'/object/sign/customisation-workflow/fixture.png?token=fixture'}
      else if(path.includes('/object/customisation-workflow/'))body={Id:fileId,Key:fileId}
      else if(path.endsWith('/functions/v1/customisation-quotation-pdf')){
        return route.fulfill({contentType:'application/pdf',body:'%PDF-1.7 fixture'})
      }
      await route.fulfill({json:body})
    })
  }
  return { attach,calls }
}

test('admin sends a quote and design, the customer accepts both, and the admin starts production',async({page,browser,baseURL})=>{
  const state=fixture()
  await state.attach(page,true)
  await page.goto(prefix)
  await expect(page.getByRole('heading',{name:'Custom Studio',exact:true,level:1})).toBeVisible()
  await expect(page.getByText('Accepted quotation value')).toBeVisible()
  await page.getByRole('link',{name:'View requests',exact:true}).click()
  await page.getByRole('link',{name:'View details'}).click()
  await page.getByRole('button',{name:'Start review'}).click()
  await page.getByRole('button',{name:'Confirm',exact:true}).click()
  await expect(page.getByText('Under review',{exact:true}).first()).toBeVisible()
  await page.getByRole('button',{name:'Quotations',exact:true}).click()
  await page.getByRole('button',{name:'Prepare quotation'}).click()
  await expect(page.getByRole('button',{name:'Save draft quotation'})).toBeEnabled()
  await page.getByLabel('Description',{exact:true}).fill('Wedding blouse')
  await page.getByLabel('Unit selling price').fill('1250')
  await page.getByLabel('Unit production cost').fill('400')
  await page.getByRole('button',{name:'Save draft quotation'}).click()
  await expect(page.getByText('Internal production cost',{exact:true})).toBeVisible()
  await page.getByRole('button',{name:'Send quotation',exact:true}).click()
  await page.getByRole('button',{name:'Confirm',exact:true}).click()
  await expect(page.getByText('Quotation sent',{exact:true})).toBeVisible()

  const customerContext=await browser.newContext({baseURL})
  try {
    const customer=await customerContext.newPage()
    await state.attach(customer,false)
    await customer.goto(`/account/custom-orders/${requestId}`)
    await expect(customer.getByRole('heading',{name:'Wedding blouse'})).toBeVisible()
    await expect(customer.getByText('Internal production cost',{exact:true})).toHaveCount(0)
    const pdf=customer.waitForEvent('download')
    await customer.getByRole('button',{name:'Download quotation PDF'}).click()
    expect((await pdf).suggestedFilename()).toBe('F18-Q-000090-V1.pdf')
    await customer.getByRole('button',{name:'Accept quotation',exact:true}).click()
    await customer.getByRole('button',{name:'Confirm',exact:true}).click()
    await expect(customer.getByText(/Quotation accepted/)).toBeVisible()

    await page.reload()
    await page.getByRole('button',{name:'Design approvals',exact:true}).click()
    await page.getByRole('button',{name:'New design version'}).click()
    await page.getByLabel('Design description').fill('Burgundy silk with embroidered neckline.')
    await page.getByRole('button',{name:'Save draft design'}).click()
    await page.getByLabel('Design previews and reference documents').setInputFiles('public/images/product-5.jpg')
    await page.getByRole('button',{name:'Send design',exact:true}).click()
    await page.getByRole('button',{name:'Confirm',exact:true}).click()
    await expect(page.getByText('Awaiting design approval',{exact:true})).toBeVisible()
    await customer.reload()
    await customer.getByRole('button',{name:'Approve version 1'}).click()
    await customer.getByRole('button',{name:'Confirm',exact:true}).click()
    await expect(customer.getByText(/Design approved/)).toBeVisible()

    await page.reload()
    await page.getByRole('button',{name:'Production',exact:true}).click()
    await page.getByRole('button',{name:'Verify payment and confirm order'}).click()
    await page.getByLabel('Payment reference').fill('BANK-000090')
    await page.getByRole('button',{name:'Confirm',exact:true}).click()
    await page.getByRole('button',{name:'Start production',exact:true}).click()
    await page.getByRole('button',{name:'Confirm',exact:true}).click()
    await expect(page.getByText('In production',{exact:true}).first()).toBeVisible()
    expect(state.calls).toEqual(['review','save_quote','send_quote','accept_quote','save_design','file_reserve','send_design',
      'approve_design','confirm_payment','start_production'])
  } finally { await customerContext.close() }
})

test('an administrator previews and publishes a category form',async({page})=>{
  const state=fixture()
  await state.attach(page,true)
  await page.goto(`${prefix}/forms?category=${categoryId}`)
  await page.getByRole('button',{name:'Add field',exact:true}).click()
  await page.getByLabel('Label',{exact:true}).fill('Neckline')
  await page.getByLabel('Field key').fill('neckline')
  await page.getByRole('button',{name:'Preview customer form'}).click()
  await expect(page.getByRole('heading',{name:'Customer form preview'})).toBeVisible()
  await expect(page.getByLabel('Neckline',{exact:true})).toBeVisible()
  await page.getByRole('button',{name:'Save form draft'}).click()
  await expect(page.getByText('Form draft saved.')).toBeVisible()
  await page.getByRole('button',{name:'Publish form',exact:true}).click()
  await page.getByRole('button',{name:'Confirm publication'}).click()
  await expect(page.getByText('Form published.')).toBeVisible()
  expect(state.calls).toEqual(['form_draft','form_publish'])
})


test('returning from checkout leaves the balance unchanged until verified and hides unconfigured actions', async ({page})=>{
  const f=fixture()
  await f.attach(page,false,true)
  await page.goto(`/account/custom-orders/${requestId}?payment=returned&razorpay_payment_link_status=paid`)
  await expect(page.getByRole('heading',{name:'Payments and documents'})).toBeVisible()
  await expect(page.getByText('Payment records update after the gateway verifies the transaction.',{exact:false})).toBeVisible()
  await expect(page.getByText('Online payment is currently unavailable.',{exact:false})).toBeVisible()
  await expect(page.getByRole('button',{name:/Pay in full|Pay advance|Download invoice/})).toHaveCount(0)
  await expect(page.getByText('Design approved',{exact:true})).toBeVisible()
  expect(f.calls).toEqual(['status'])
})

test('admin financial report accepts category filters and exports the results',async({page})=>{
  const f=fixture()
  await f.attach(page,true,true)
  await page.goto('/admin/custom-studio/finances')
  await expect(page.getByRole('heading',{name:'Custom Studio finances'})).toBeVisible()
  await page.getByLabel('Group by').selectOption('category')
  await page.getByRole('button',{name:'Run report'}).click()
  await expect.poll(()=>f.calls.at(-1)).toBe('category')
  await expect(page.getByRole('rowheader',{name:'Wedding apparel'})).toBeVisible()
  const filename=page.waitForEvent('download')
  await page.getByRole('button',{name:'Download CSV'}).click()
  expect((await filename).suggestedFilename()).toMatch(/^studio-finances-.*[.]csv$/)
})

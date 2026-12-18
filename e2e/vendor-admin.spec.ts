import { expect, test, type Page } from '@playwright/test'

const projectRef = process.env.E2E_SUPABASE_REF ?? 'xfrrpvwaenbagwdguxbn'
const profileChange = '00000000-0000-4000-8000-000000000068'
const documentId = '00000000-0000-4000-8000-000000000063'
const categoryId = '00000000-0000-4000-8000-000000000064'
const vendorId = '00000000-0000-4000-8000-000000000061'
const user = {
  id: '00000000-0000-4000-8000-000000000062',
  aud: 'authenticated',
  role: 'authenticated',
  email: 'vendor-review@example.test',
  app_metadata: {},
  user_metadata: { full_name: 'Test administrator' },
  created_at: '2026-12-01T00:00:00Z',
}
const vendor = {
  id: vendorId, store_name: 'Fixture Store', business_name: 'Fixture Business', owner_name: 'Fixture Owner',
  status: 'pending_verification', created_at: '2026-12-01T00:00:00Z', submitted_at: null, onboarding_completed: true,
  onboarding_step: 7, categories: [], document_count: 0, products: 0, orders: 0, earnings: [], requirements: ['Upload business verification documents'],
}

async function mockVendorReview(page: Page, roles: string[] = ['admin'], complete = false, existingApproved = false, requiresMfa = false) {
  const encode = (value: object) => Buffer.from(JSON.stringify(value)).toString('base64url')
  const expireAt = Math.floor(Date.now()/1000)+3600
  const sessionFor = (aal: 'aal1' | 'aal2') => ({
    access_token:`${encode({alg:'none',typ:'JWT'})}.${encode({sub:user.id,role:'authenticated',aal,exp:expireAt})}.signature`,
    refresh_token:'fixture',token_type:'bearer',expires_at:expireAt,expires_in:3600,user,
  })
  const upgradedSession = sessionFor('aal2')
  const mutations: Record<string, unknown>[] = []
  let status = existingApproved ? 'approved' : vendor.status
  let verified = false
  let categoryApproved = false
  let remarks: string | null = null
  let profileState = 'pending'
  await page.addInitScript(({key,session})=>localStorage.setItem(key,JSON.stringify(session)),{
    key:`sb-${projectRef}-auth-token`,
    session:sessionFor(requiresMfa?'aal1':'aal2'),
  })
  await page.route('https://*.supabase.co/**',async route=>{
    const path = new URL(route.request().url()).pathname
    let body: unknown = []
    if (path.endsWith('/auth/v1/user')) body={...user,factors:[{id:'factor-1',factor_type:'totp',status:'verified'}]}
    else if (path.endsWith('/auth/v1/factors/factor-1/challenge')) body={id:'challenge-1',expires_at:expireAt}
    else if (path.endsWith('/auth/v1/factors/factor-1/verify')) body=upgradedSession
    else if (path.endsWith('/rpc/get_my_roles')) body=roles
    else if (path.endsWith('/rpc/admin_vendor_queue_count')) body=['draft','approved'].includes(status)?0:1
    else if (path.endsWith('/rpc/admin_vendor_list')) body={count:status==='draft'?0:1,rows:status==='draft'?[]:[{...vendor,status}],business_types:[]}
    else if (path.endsWith('/rpc/admin_vendor_profile')) body={
      account:{...vendor,status},requirements:complete
        ? [...(!verified?['Verify document']:[]),...(!categoryApproved?['Approve category']:[])] : vendor.requirements,
      addresses:[{id:'address-fixture',address_type:'pickup',address_line1:'12 Test Road',city:'Mysuru',
        postal_code:'570001',country:'IN',landmark:'Warehouse gate',contact_name:'Pickup contact',contact_number:'1234567890'}],
      agreements:[],activity:[],
      bank_accounts:[{id:'bank-fixture',account_holder_name:'Fixture Owner',bank_name:'Fixture Bank',
        account_on_file:true,masked_account_number:'••••1234',status:'pending'}],
      memberships:[{user_id:user.id,role:'owner',is_account_creator:true,created_at:vendor.created_at}],
      documents:complete?[{id:documentId,document_type:'identity',status:verified?'verified':'pending',
        filename:'identity.pdf',created_at:vendor.created_at,preview_available:true}]:[],
      categories:complete?[{id:categoryId,name:'Fixture category',is_active:true,approved_at:categoryApproved?vendor.created_at:null}]:[],
    }
    else if (path.endsWith('/rpc/vendor_profile_change_inbox')) {
      expect(route.request().postDataJSON()).toMatchObject({target:vendorId,side:'admin',change_id:profileChange})
      body={profile:{store_name:'Fixture Store'},can_submit:false,count:1,rows:[{id:profileChange,state:profileState,
        baseline:{store_name:'Fixture Store'},proposed:{store_name:'Curated Fixture Store'},created_at:vendor.created_at,
        review_note:profileState==='approved'?'Checked the business identity.':null}]}
    }
    else if (path.endsWith('/rpc/admin_review_vendor_profile_change')) {
      mutations.push(route.request().postDataJSON())
      profileState='approved'
      body={id:profileChange,state:profileState}
    }
    else if (path.endsWith('/rpc/admin_vendor_evidence_queue')) body={count:0,rows:[]}
    else if (path.endsWith('/rpc/admin_vendor_documents')) body={count:0,rows:[]}
    else if (path.endsWith('/rpc/admin_vendor_storage_settings')) body={documents:null,media:null,private_buckets:[]}

    else if (path.endsWith('/rpc/admin_vendor_category_verification')) body={
      categories:complete||existingApproved?[{
        id:categoryId,name:'Fixture category',approved_at:categoryApproved?vendor.created_at:null,
        review_note:remarks,corrections_requested_at:remarks?vendor.created_at:null,can_review:!categoryApproved,
        blockers:verified?[]:[complete?'Verify required document: identity':'Upload required document: identity'],
        documents:[{document_type:'identity',expiry_required:false,document_id:complete?documentId:null,
          filename:complete?'identity.pdf':null,expires_on:null,state:verified?'verified':complete?'unverified':'missing'}],
      }]:[],
      documents:complete?{[documentId]:{expires_on:null,expired:false,expiry_required:false,can_review:true}}:{},
    }
    else if (path.endsWith('/functions/v1/vendor-verification-document')) {
      expect(route.request().postDataJSON()).toEqual({ evidence_id: documentId, side: 'admin', download: false })
      body={signed_url:`https://${projectRef}.supabase.co/storage/v1/object/sign/private-fixture/identity.pdf?token=fixture`,
        mime_type:'application/pdf',expires_in:60}
    }
    else if (path.endsWith('/rpc/admin_review_vendor_evidence_dated')) {
      const payload=route.request().postDataJSON() as Record<string, unknown>
      mutations.push(payload)
      if (payload.operation==='verify_document') verified=true
      if (payload.operation==='approve_category') categoryApproved=true
      if (payload.operation==='request_category_corrections') remarks=String(payload.note)
      body=null
    }
    else if (path.endsWith('/rpc/admin_review_vendor')) {
      const payload = route.request().postDataJSON() as Record<string, unknown>
      mutations.push(payload)
      status=payload.operation==='start'?'under_review':payload.operation==='approve'?'approved':'draft'
      body=null
    }
    await route.fulfill({status:200,contentType:'application/json',headers:{'Content-Range':'*/0'},body:JSON.stringify(body)})
  })
  return mutations
}

test('vendor routes prompt for MFA in development before loading data and restore the requested URL',async({page})=>{
  await mockVendorReview(page,['admin'],false,false,true)
  const requests: string[] = []
  page.on('request',request=>{
    if (new URL(request.url()).pathname.includes('/rpc/admin_vendor_')) requests.push(request.headers().authorization)
  })

  await page.goto('/admin/products')
  await page.getByRole('button',{name:'Vendor Management'}).click()
  await page.getByRole('link',{name:'Pending Approvals'}).click()
  await expect(page.getByLabel('Authentication code')).toBeVisible()
  expect(requests).toEqual([])

  await page.getByLabel('Authentication code').fill('123456')
  await page.getByRole('button',{name:'Verify and continue'}).click()
  await expect(page).toHaveURL(/\/admin\/vendors\/approvals$/)
  await expect(page.getByText('Fixture Business')).toBeVisible()
  expect(requests.length).toBeGreaterThan(0)
  for (const authorization of requests) {
    const payload = Buffer.from(authorization.split('.')[1],'base64url').toString()
    expect(JSON.parse(payload).aal).toBe('aal2')
  }
})

test('vendor section follows Sales and keeps the scroll pane independent of the sidebar footer',async({page})=>{
  await mockVendorReview(page)
  await page.setViewportSize({width:1440,height:900})
  await page.goto('/admin/products')
  const nav = page.getByRole('navigation',{name:'Admin navigation'})
  const toggle = nav.getByRole('button',{name:'Vendor Management'})
  await expect(toggle).toHaveAttribute('aria-expanded','false')
  await expect(nav.getByRole('heading')).toHaveText(['Overview','Catalogue','Sales','Vendor Management','Custom Studio','Logistics','Finance','Marketing','Management'])
  await page.getByRole('button',{name:'Collapse sidebar',exact:true}).click()
  await expect(page.locator('.admin-shell')).toHaveClass(/is-collapsed/)
  await toggle.click()
  await expect(toggle).toHaveAttribute('aria-expanded','true')
  await expect(nav.getByRole('link',{name:/Pending Approvals/})).toContainText('1')
  const footer = page.getByRole('button',{name:'Logout',exact:true})
  const before = await footer.boundingBox()
  await nav.evaluate(element=>{element.scrollTop=element.scrollHeight})
  expect(await footer.boundingBox()).toEqual(before)
  await nav.getByRole('link',{name:/Pending Approvals/}).click()
  await expect(page.getByRole('heading',{name:'Pending Approvals',exact:true})).toBeVisible()
  await expect(nav.getByRole('link',{name:/Pending Approvals/})).toHaveClass('active')
})

test('incomplete vendor review sends a correction request through the approval RPC',async({page})=>{
  const mutations = await mockVendorReview(page)
  await page.goto('/admin/vendors/approvals')
  await expect(page.getByText('Fixture Business')).toBeVisible()
  await page.getByRole('link',{name:'Review vendor'}).click()
  await page.getByRole('button',{name:'Start review',exact:true}).click()
  await page.getByRole('dialog').getByRole('button',{name:'Start review',exact:true}).click()
  await expect(page.getByRole('button',{name:'Approve vendor',exact:true})).toBeDisabled()
  await page.getByRole('button',{name:'Request corrections or documents',exact:true}).click()
  const dialog = page.getByRole('dialog')
  await dialog.getByLabel('Remarks (required)').fill('Please submit the missing verification documents.')
  await dialog.getByRole('button',{name:'Request corrections or documents',exact:true}).click()
  await expect(dialog).toHaveCount(0)
  expect(mutations.map(item=>item.operation)).toEqual(['start','corrections'])
  expect(mutations[1]).toMatchObject({target:vendorId,note:'Please submit the missing verification documents.'})
})

for (const width of [390,768]) {
  test(`vendor admin navigation fits at ${width}px`,async({page})=>{
    await mockVendorReview(page)
    await page.setViewportSize({width,height:844})
    await page.goto('/admin/vendors/documents')
    await expect(page.getByRole('heading',{name:'Document Verification',exact:true})).toBeVisible()
    await page.getByRole('button',{name:'Open navigation'}).click()
    const nav=page.getByRole('navigation',{name:'Admin navigation'})
    await expect(nav.getByRole('button',{name:'Vendor Management'})).toHaveAttribute('aria-expanded','true')
    await expect(nav.getByRole('link',{name:'Document Verification'})).toHaveClass('active')
    expect(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth)).toBe(true)
    await nav.getByRole('link',{name:/Pending Approvals/}).click()
    await expect(page.getByRole('heading',{name:'Pending Approvals',exact:true})).toBeVisible()
    await expect(page.locator('.admin-sidebar')).not.toHaveClass(/is-open/)
  })
}

test('a signed-in non-admin cannot open vendor approvals',async({page})=>{
  await mockVendorReview(page,['customer'])
  await page.goto('/admin/vendors/approvals')
  await expect(page).toHaveURL(/\/admin\/login$/)
  await expect(page.getByRole('heading',{name:'Pending Approvals',exact:true})).toHaveCount(0)
})

test('an admin reviews signed evidence and confirms a complete vendor approval',async({page})=>{
  const mutations = await mockVendorReview(page,['admin'],true)
  await page.goto(`/admin/vendors/${vendorId}`)
  await page.getByRole('button',{name:'Start review',exact:true}).click()
  await page.getByRole('dialog').getByRole('button',{name:'Start review',exact:true}).click()
  await page.getByRole('navigation',{name:'Vendor profile sections'}).getByRole('button',{name:'Documents',exact:true}).click()
  await page.getByRole('button',{name:'Preview or download'}).click()
  await expect(page.getByRole('dialog').locator('iframe')).toHaveAttribute('src',/private-fixture.*token=fixture/)
  await page.getByRole('dialog').getByRole('button',{name:'Close',exact:true}).click()
  await page.getByRole('button',{name:'Verify',exact:true}).click()
  await page.getByRole('dialog').getByRole('button',{name:'Verify document',exact:true}).click()
  await expect(page.getByRole('dialog')).toHaveCount(0)
  await page.getByRole('navigation',{name:'Vendor profile sections'}).getByRole('button',{name:'Category permissions',exact:true}).click()
  await page.getByRole('button',{name:'Approve category',exact:true}).click()
  await page.getByRole('dialog').getByRole('button',{name:'Approve category',exact:true}).click()
  await expect(page.getByRole('dialog')).toHaveCount(0)
  await page.getByRole('button',{name:'Approve vendor',exact:true}).click()
  const approval=page.getByRole('dialog')
  await approval.getByLabel('Remarks (required)').fill('Reviewed the required evidence.')
  await expect(approval.getByRole('button',{name:'Approve vendor',exact:true})).toBeDisabled()
  await approval.getByRole('checkbox').check()
  await approval.getByRole('button',{name:'Approve vendor',exact:true}).click()
  await expect(approval).toHaveCount(0)
  await expect(page.locator('.admin-vendor-profile-heading')).toContainText('Approved')
  expect(mutations.map(item=>item.operation)).toEqual(['start','verify_document','approve_category','approve'])
  expect(mutations[3]).toMatchObject({target:vendorId,attest:true})
})

for (const width of [390,1440]) {
  test(`additional category review blocks missing evidence and sends corrections at ${width}px`,async({page})=>{
    const mutations=await mockVendorReview(page,['admin'],false,true)
    await page.setViewportSize({width,height:850})
    await page.goto(`/admin/vendors/${vendorId}?tab=categories`)
    const category=page.getByRole('region',{name:'Fixture category'})
    await expect(category.getByRole('button',{name:'Approve category'})).toBeDisabled()
    await expect(category.getByRole('cell',{name:'Missing',exact:true})).toBeVisible()
    await category.getByRole('button',{name:'Request Corrections'}).click()
    const dialog=page.getByRole('dialog')
    await expect(dialog.getByRole('button',{name:'Request Corrections'})).toBeDisabled()
    await dialog.getByLabel('Remarks (required)').fill('Upload the required identity document.')
    await dialog.getByRole('button',{name:'Request Corrections'}).click()
    await expect(category.getByText('Upload the required identity document.')).toBeVisible()
    expect(mutations).toEqual([{target:vendorId,evidence:categoryId,operation:'request_category_corrections',
      note:'Upload the required identity document.',valid_until:null}])
    expect(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth)).toBe(true)
  })
}


test('Vendor Settings links to the existing account profile and scoped review tabs', async ({page})=>{
  const mutations = await mockVendorReview(page,['admin'],true,true)
  await page.goto('/admin/vendors/settings')
  const settings = page.getByRole('region',{name:'Vendor account review'})
  await settings.getByRole('link',{name:'All Vendors'}).click()
  await page.getByRole('link',{name:'View vendor'}).click()
  const tabs = page.getByRole('navigation',{name:'Vendor profile sections'})
  await expect(page.getByRole('heading',{name:'Account status',exact:true})).toBeVisible()
  await tabs.getByRole('button',{name:'Business profile'}).click()
  await expect(page.getByRole('region',{name:'Business profile'}).getByText('Fixture Business',{exact:true})).toBeVisible()
  await tabs.getByRole('button',{name:'Addresses'}).click()
  await expect(page.getByRole('cell',{name:'Pickup contact'})).toBeVisible()
  await expect(page.getByRole('cell',{name:'1234567890'})).toBeVisible()
  await tabs.getByRole('button',{name:'Banking status'}).click()
  await expect(page.getByRole('cell',{name:'••••1234'})).toBeVisible()
  await expect(page.getByRole('cell',{name:'pending',exact:true})).toBeVisible()
  await page.getByRole('button',{name:'Review verification documents'}).click()
  await expect(page.getByRole('heading',{name:'Documents',exact:true})).toBeVisible()
  await tabs.getByRole('button',{name:'Membership'}).click()
  await expect(page.getByRole('cell',{name:'Owner',exact:true})).toBeVisible()
  await expect(page.getByRole('button',{name:'Invite member'})).toHaveCount(0)
  await tabs.getByRole('button',{name:'Account history'}).click()
  await expect(page.getByText('No account activity has been recorded.')).toBeVisible()
  expect(mutations).toEqual([])
})


test('Admin can open and approve the exact proposed profile change',async ({page})=>{
  const mutations=await mockVendorReview(page,['admin'],true,true)
  await page.goto(`/admin/vendors/${vendorId}?tab=profile-changes&change=${profileChange}`)
  await expect(page.getByRole('cell',{name:'Curated Fixture Store'})).toBeVisible()
  await page.getByLabel('Review reason').fill('Checked the business identity.')
  await page.getByRole('button',{name:'Approve changes'}).click()
  await expect(page.getByText('Checked the business identity.',{exact:true})).toBeVisible()
  expect(mutations[0]).toEqual({target:vendorId,change_id:profileChange,approve:true,note:'Checked the business identity.'})
})

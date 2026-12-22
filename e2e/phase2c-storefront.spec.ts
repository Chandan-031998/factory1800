import { expect, test, type Page } from '@playwright/test'

const id=(n:number)=>`2c000000-0000-4000-8000-${String(n).padStart(12,'0')}`
const owner=id(1)
const reference=id(33)
const profile={id:owner,full_name:'Fixture Buyer',phone:null,marketing_consent:false}
const order={
  id:reference,number:'F18-PHASE2C',status:'packed',created_at:'2026-12-21T00:00:00Z',payment_status:'pending',payment_method:'cod',
  subtotal_paise:180000,tax_paise:0,shipping_paise:5000,discount_paise:0,total_paise:185000,
  shipping_address:{recipient_name:'Fixture Buyer',line1:'Original checkout address',city:'Mysuru',state:'Karnataka',postal_code:'570001',country_code:'IN'},
  can_request_return:false,can_cancel:false,return_items:null,
  items:[{id:id(34),name:'Fixture silk saree',variant:'Blue',sku:'F18-SILK',original_quantity:2,active_quantity:1,
    unit_price_paise:180000,discount_paise:0,line_total_paise:360000,image_path:null}],
  tracking:{platform_stage:'packed',history:[],shipments:[],platform_packages:[
    {id:id(35),courier:'Fixture Courier',tracking_number:'P-1',tracking_url:'https://courier.example.test/P-1',
      status:'handed_over',items:[{product:'Fixture silk saree',variant:'Blue',quantity:1}]},
  ]},
}
const project=process.env.E2E_SUPABASE_REF??'phase2c-fixture'
const encode=(value:object)=>Buffer.from(JSON.stringify(value)).toString('base64url')
async function signInFixture(page:Page,actor:string,role:'customer'|'admin') {
  const exp=Math.floor(Date.now()/1000)+3600
  const user={id:actor,email:`${role}@example.test`,aud:'authenticated',app_metadata:{},user_metadata:{}}
  await page.addInitScript(({session,key})=>localStorage.setItem(key,JSON.stringify(session)),{
    key:`sb-${project}-auth-token`,
    session:{access_token:`${encode({alg:'none'})}.${encode({sub:actor,aal:role==='admin'?'aal2':'aal1',exp})}.fixture`,
      expires_at:exp,refresh_token:'fixture',user},
  })
  return user
}

test('customer registers, signs in with a password and signs out',async({page})=>{
  const email='shopper@example.test'
  const user={id:owner,email,aud:'authenticated',app_metadata:{},user_metadata:{full_name:'Fixture Buyer'}}
  const operations:string[]=[]
  await page.route('https://*.supabase.co/**',async route=>{
    const path=new URL(route.request().url()).pathname
    if(path.endsWith('/auth/v1/signup')){
      expect(route.request().postDataJSON()).toMatchObject({email,data:{full_name:'Fixture Buyer'}})
      operations.push('signup')
      return route.fulfill({json:user})
    }
    if(path.endsWith('/auth/v1/token')){
      expect(route.request().postDataJSON()).toMatchObject({email})
      operations.push('login')
      const exp=Math.floor(Date.now()/1000)+3600
      return route.fulfill({json:{access_token:`${encode({alg:'none'})}.${encode({sub:owner,aal:'aal1',exp})}.fixture`,
        expires_at:exp,expires_in:3600,refresh_token:'fixture',token_type:'bearer',user}})
    }
    if(path.endsWith('/auth/v1/logout')){
      operations.push('logout')
      return route.fulfill({status:204})
    }
    const name=path.split('/').at(-1)
    return route.fulfill({json:name==='user'?user:name==='profiles'?profile:name==='get_my_roles'?['customer']:[]})
  })
  await page.goto('/register')
  await page.getByLabel('Full name').fill('Fixture Buyer')
  await page.getByLabel('Email address').fill(email)
  await page.getByLabel('Password',{exact:true}).fill('fixture-pass')
  await page.getByRole('button',{name:'Create account'}).click()
  await expect(page.getByText('Check your email to verify your account before signing in.')).toBeVisible()
  await page.getByRole('link',{name:'Sign in',exact:true}).click()
  await page.getByLabel('Email address').fill(email)
  await page.getByLabel('Password',{exact:true}).fill('fixture-pass')
  await page.getByRole('button',{name:'Sign in',exact:true}).click()
  await expect(page).toHaveURL(/\/account$/)
  await page.getByRole('button',{name:'Sign out'}).click()
  await expect(page.getByRole('button',{name:'Sign out'})).toHaveCount(0)
  await page.goto('/account')
  await expect(page).toHaveURL(/\/login/)
  expect(operations).toEqual(['signup','login','logout'])
})

for(const width of [320,768,1440]) {
  test(`owner order detail fits ${width}px and retains partial dispatch information`,async({page})=>{
    const user=await signInFixture(page,owner,'customer')
    await page.setViewportSize({width,height:980})
    await page.route('https://*.supabase.co/**',async route=>{
      const name=new URL(route.request().url()).pathname.split('/').at(-1)
      const result=name==='user'?user:name==='get_my_roles'?['customer']:name==='my_storefront_order_detail'?order:[]
      await route.fulfill({json:result})
    })
    await page.goto(`/account/orders/${reference}`)
    await expect(page.getByRole('heading',{name:order.number})).toBeVisible()
    await expect(page.getByText('Ordered 2 · Active 1 · Cancelled 1')).toBeVisible()
    await expect(page.getByText(/Original checkout address/)).toBeVisible()
    await expect(page.getByRole('heading',{name:'Package 1 · Shipped'})).toBeVisible()
    await expect(page.getByRole('link',{name:'Open courier tracking'})).toHaveAttribute('href','https://courier.example.test/P-1')
    expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBeLessThanOrEqual(width+1)
  })
}

test('a different buyer receives an unavailable order response',async({page})=>{
  const user=await signInFixture(page,id(2),'customer')
  await page.route('https://*.supabase.co/**',async route=>{
    const name=new URL(route.request().url()).pathname.split('/').at(-1)
    if(name==='my_storefront_order_detail')return route.fulfill({status:400,json:{message:'Order unavailable'}})
    await route.fulfill({json:name==='user'?user:name==='get_my_roles'?['customer']:[]})
  })
  await page.goto(`/account/orders/${reference}`)
  await expect(page.getByRole('alert').filter({hasText:'Order unavailable'})).toBeVisible()
  await expect(page.getByRole('heading',{name:order.number})).toHaveCount(0)
})

test('customer adds, edits, defaults and deletes saved addresses',async({page})=>{
  const user=await signInFixture(page,owner,'customer')
  const addresses:Array<Record<string,unknown>&{id:string}>=[]
  const operations:string[]=[]
  await page.route('https://*.supabase.co/**',async route=>{
    const name=new URL(route.request().url()).pathname.split('/').at(-1)
    let result:unknown=[]
    if(name==='user')result=user
    if(name==='profiles')result=profile
    if(name==='addresses')result=addresses
    if(name==='manage_my_address'){
      const payload=route.request().postDataJSON()
      operations.push(payload.operation)
      const existing=addresses.find(item=>item.id===payload.target)
      if(payload.operation==='save') {
        if(existing)Object.assign(existing,payload.details)
        else addresses.push({id:id(100+addresses.length),...payload.details,is_default:addresses.length===0})
      } else if(payload.operation==='make_default'){
        for(const entry of addresses)entry.is_default=entry.id===payload.target
      } else if(existing){
        addresses.splice(addresses.indexOf(existing),1)
        if(existing.is_default&&addresses.length)addresses[0].is_default=true
      }
      result=existing??addresses.at(-1)??{}
    }
    await route.fulfill({json:result})
  })
  await page.goto('/account')
  await page.getByRole('button',{name:'Addresses',exact:true}).click()
  async function fill(label:string,line:string) {
    await page.getByLabel('Address label').fill(label)
    await page.getByLabel('Recipient name').fill('Fixture Buyer')
    await page.getByLabel('Street address').fill(line)
    await page.getByLabel('City').fill('Mysuru')
    await page.getByLabel('State').fill('Karnataka')
    await page.getByLabel('PIN code').fill('570001')
    await page.getByRole('button',{name:'Save address'}).click()
    await expect(page.getByText(line,{exact:true})).toBeVisible()
  }
  await fill('Home','One fixture lane')
  await fill('Work','Two fixture lanes')
  await page.getByRole('button',{name:'Edit Work'}).click()
  await fill('Work','Edited fixture lane')
  await page.getByRole('button',{name:'Make default'}).click()
  await expect(page.getByRole('article').filter({hasText:'Edited fixture lane'}).getByText('Default',{exact:true})).toBeVisible()
  await page.getByRole('button',{name:'Delete Work'}).click()
  await page.getByRole('button',{name:'Confirm delete'}).click()
  await expect(page.getByText('Edited fixture lane',{exact:true})).toHaveCount(0)
  expect(operations).toEqual(['save','save','save','make_default','delete'])
})

test('published homepage content appears in a separate storefront context and hides on refresh',async({browser,page})=>{
  const admin=await signInFixture(page,id(5),'admin')
  const section={id:id(48),section_key:'phase2c-announcement',section_type:'promotion',heading:'Fixture seasonal edit',
    content:{copy:'A preview from the admin portal'},sort_order:1,is_published:false,created_at:'2026-12-21T00:00:00Z'}
  await page.route('https://*.supabase.co/**',async route=>{
    const name=new URL(route.request().url()).pathname.split('/').at(-1)
    let result:unknown=[]
    if(name==='user')result=admin
    if(name==='get_my_roles')result=['admin']
    if(name==='get_my_permissions')result=['content.manage']
    if(name==='homepage_sections') {
      if(route.request().method()==='PATCH'){
        Object.assign(section,route.request().postDataJSON())
        result=section
      } else result=[section]
    }
    await route.fulfill({json:result,headers:{'Content-Range':'0-0/1'}})
  })
  const storefrontContext=await browser.newContext()
  try {
    const storefront=await storefrontContext.newPage()
    await storefront.route('https://*.supabase.co/**',async route=>{
      const name=new URL(route.request().url()).pathname.split('/').at(-1)
      const result=name==='homepage_sections'&&section.is_published?[section]:name==='search_catalog'?{items:[],total:0}:[]
      await route.fulfill({json:result})
    })
    await page.goto('/admin/banners')
    await page.getByRole('button',{name:'Homepage sections',exact:true}).click()
    await page.getByRole('button',{name:'Publish',exact:true}).click()
    await expect(page.getByRole('button',{name:'Hide',exact:true})).toBeVisible()
    await storefront.goto('/')
    await expect(storefront.getByRole('heading',{name:'Fixture seasonal edit'})).toBeVisible()
    await page.getByRole('button',{name:'Hide',exact:true}).click()
    await expect(page.getByRole('button',{name:'Publish',exact:true})).toBeVisible()
    await storefront.reload()
    await expect(storefront.getByRole('heading',{name:'Fixture seasonal edit'})).toHaveCount(0)
  } finally {
    await storefrontContext.close()
  }
})

test('guest cart merges into one account and unavailable lines never leak into the next account',async({page})=>{
  const guestVariant=id(61)
  const guestProduct=id(60)
  const cartId=id(62)
  const writes:string[]=[]
  let login=0
  let cart:Array<{variant_id:string;quantity:number}>=[]
  await page.addInitScript(({variant,product})=>{
    if(localStorage.getItem('phase2c.guest.initialized'))return
    localStorage.setItem('phase2c.guest.initialized','yes')
    localStorage.setItem('fact18-shopping',JSON.stringify({state:{cartOwner:null,
      cart:[{variantId:variant,productId:product,quantity:2,colour:'Blue',size:''}],wishlist:[],recentlyViewed:[]},version:0}))
  },{variant:guestVariant,product:guestProduct})
  await page.route('https://*.supabase.co/**',async route=>{
    const path=new URL(route.request().url()).pathname
    const name=path.split('/').at(-1)
    const method=route.request().method()
    const exp=Math.floor(Date.now()/1000)+3600
    if(path.endsWith('/auth/v1/token')) {
      login+=1
      if(login===2)cart=[]
      const actor=id(login)
      const user={id:actor,aud:'authenticated',email:`buyer${login}@example.test`,app_metadata:{},user_metadata:{}}
      return route.fulfill({json:{access_token:`${encode({alg:'none'})}.${encode({sub:actor,aal:'aal1',exp})}.fixture`,
        refresh_token:'fixture',expires_in:3600,expires_at:exp,token_type:'bearer',user}})
    }
    if(path.endsWith('/auth/v1/logout'))return route.fulfill({status:204})
    let response:unknown=[]
    if(path.endsWith('/auth/v1/user'))response={id:id(login),aud:'authenticated',app_metadata:{},user_metadata:{}}
    if(name==='get_my_roles')response=['customer']
    if(name==='profiles')response={...profile,id:id(login)}
    if(name==='carts')response={id:cartId,status:'active',user_id:id(login)}
    if(name==='wishlists')response={id:id(90)}
    if(name==='cart_items') {
      if(method==='POST'){
        const entry=route.request().postDataJSON()
        writes.push(id(login))
        cart=[{variant_id:entry.variant_id,quantity:entry.quantity}]
      } else response=cart
    }
    if(name==='calculate_cart')response={subtotal_paise:0,discount_paise:0,shipping_paise:0,tax_paise:0,total_paise:0,
      invalid_items:cart.length,items:cart.map(item=>({...item,name:'Archived fixture saree',valid:false,available:0,unit_price_paise:0}))}
    if(name==='search_catalog')response={items:[],total:0}
    await route.fulfill({json:response})
  })
  async function loginAs(number:number) {
    await page.goto('/login')
    await page.getByLabel('Email address').fill(`buyer${number}@example.test`)
    await page.getByLabel('Password',{exact:true}).fill('fixture-password')
    await page.getByRole('button',{name:'Sign in',exact:true}).click()
    await expect(page).toHaveURL(/\/account$/)
  }
  await loginAs(1)
  await expect.poll(()=>writes).toEqual([owner])
  await page.goto('/cart')
  await expect(page.getByRole('alert').filter({hasText:'Unavailable or insufficient stock'})).toBeVisible()
  await expect(page.getByRole('button',{name:'Resolve unavailable items'})).toBeDisabled()
  await page.goto('/account')
  await page.getByRole('button',{name:'Sign out',exact:true}).click()
  await expect(page).toHaveURL(/\/$/)
  await expect.poll(()=>page.evaluate(()=>JSON.parse(localStorage.getItem('fact18-shopping')??'{}').state.cart)).toEqual([])
  await loginAs(2)
  await page.goto('/cart')
  await expect(page.getByRole('heading',{name:'Your bag is empty'})).toBeVisible()
  expect(writes).toEqual([owner])
})

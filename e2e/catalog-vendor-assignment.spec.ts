import { expect, test } from '@playwright/test'

const ref=process.env.E2E_SUPABASE_REF??'xfrrpvwaenbagwdguxbn'
const admin={id:'19100000-0000-4000-8000-000000000001',email:'catalog-test@example.test',
  aud:'authenticated',role:'authenticated',user_metadata:{full_name:'Catalogue Admin'},app_metadata:{}}
const vendor={id:'19100000-0000-4000-8000-000000000002',store_name:'Silk Workshop'}
const category={id:'19100000-0000-4000-8000-000000000003',name:'Sarees',slug:'sarees'}
const products=['Rose silk','Green cotton'].map((name,index)=>({
  id:`19100000-0000-4000-8000-00000000001${index}`,name,status:'draft',category_id:category.id,
  slug:name.toLowerCase().replace(' ','-'),updated_at:'2026-12-16T00:00:00Z',
}))
const variants=products.map((product,index)=>({
  id:`19100000-0000-4000-8000-00000000002${index}`,product_id:product.id,title:'Default',
  selling_price_paise:120000,sku:`TEST-${index}`,is_active:true,
}))

test('assigns selected products with independent prices and preparation times at mobile width',async({page})=>{
  const encode=(value:object)=>Buffer.from(JSON.stringify(value)).toString('base64url')
  const expires_at=Math.floor(Date.now()/1000)+3600
  const access_token=`${encode({alg:'none'})}.${encode({sub:admin.id,aal:'aal2',exp:expires_at})}.signature`
  await page.addInitScript(({key,session})=>localStorage.setItem(key,JSON.stringify(session)),{
    key:`sb-${ref}-auth-token`,session:{access_token,refresh_token:'fixture',expires_at,user:admin},
  })
  const saved:unknown[]=[]
  let active:unknown[]=[]
  await page.route('https://*.supabase.co/**',async route=>{
    const url=new URL(route.request().url())
    let value:unknown=[]
    if (url.pathname.endsWith('/auth/v1/user')) value=admin
    else if(url.pathname.endsWith('/get_my_roles')) value=['admin']
    else if(url.pathname.endsWith('/admin_catalog_assignment_state')) value=active
    else if(url.pathname.endsWith('/admin_catalog_vendor_choices')) value=[vendor]
    else if(url.pathname.endsWith('/admin_save_catalog_assignments')) {
      const data=route.request().postDataJSON()
      saved.push(data)
      active=data.assignments.map((item: {product_id:string})=>({...item,id:item.product_id,vendor_id:vendor.id,vendor_name:vendor.store_name}))
      value=null
    } else if(url.pathname.endsWith('/products')) {
      const id=url.searchParams.get('id')
      value=id?.startsWith('eq.')?products.find(product=>product.id===id.slice(3)):products
    } else if(url.pathname.endsWith('/product_variants')) {
      const product=url.searchParams.get('product_id')
      value=product?.startsWith('eq.')?variants.filter(item=>item.product_id===product.slice(3)):variants
    } else if(url.pathname.endsWith('/categories')) value=[category]
    await route.fulfill({status:200,contentType:'application/json',headers:{'Content-Range':'0-1/2'},body:JSON.stringify(value)})
  })
  await page.setViewportSize({width:390,height:844})
  await page.goto('/admin/vendors/assignments')
  await page.getByRole('checkbox',{name:'Select all products on this page'}).check()
  await page.getByRole('button',{name:'Assign vendor (2)'}).click()
  const dialog=page.getByRole('dialog',{name:'Vendor product assignment'})
  await expect(dialog).toBeVisible()
  await dialog.getByLabel('Search eligible vendors').fill('Silk')
  await dialog.getByRole('combobox',{name:'Vendor',exact:true}).selectOption(vendor.id)
  const prices=dialog.getByLabel('Agreed vendor unit price (₹)')
  const days=dialog.getByLabel('Preparation days')
  await prices.nth(0).fill('375.50')
  await prices.nth(1).fill('495')
  await days.nth(0).fill('3')
  await days.nth(1).fill('5')
  await dialog.getByRole('button',{name:'Save assignment'}).click()
  await expect(page.getByRole('status').filter({hasText:'Vendor assignment saved.'})).toBeVisible()
  expect(saved).toEqual([{supplier:vendor.id,assignments:products.map((item,index)=>({
    product_id:item.id,expected_assignment_id:null,supply_price_paise:[37550,49500][index],
    preparation_days:[3,5][index],customization_available:false,notes:'',
  }))}])
  await expect(page.getByRole('cell',{name:'Silk Workshop'})).toHaveCount(2)
  expect(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth)).toBe(true)
})

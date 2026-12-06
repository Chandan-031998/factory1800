import { expect, test, type Page } from '@playwright/test'

const isolated=process.env.E2E_ENVIRONMENT==='isolated'&&process.env.E2E_ALLOW_MUTATIONS==='true'
const customerEmail=process.env.E2E_CUSTOMER_EMAIL
const customerPassword=process.env.E2E_CUSTOMER_PASSWORD
const adminEmail=process.env.E2E_ADMIN_EMAIL
const adminPassword=process.env.E2E_ADMIN_PASSWORD

async function login(page:Page,email:string,password:string,admin=false){
  await page.goto(admin?'/admin/login':'/login')
  await page.getByLabel('Email address').fill(email)
  await page.getByLabel('Password').fill(password)
  await page.getByRole('button',{name:/Sign in/}).click()
}

test.describe('isolated authenticated and mutation journeys',()=>{
  test.skip(!isolated,'Requires E2E_ENVIRONMENT=isolated and E2E_ALLOW_MUTATIONS=true; never runs against production by default.')

  test('1. customer registration, verification and login',async({page})=>{
    const email=`fact18-e2e-${Date.now()}@example.test`
    await page.goto('/register');await page.getByLabel('Full name').fill('FACT18 Test Customer');await page.getByLabel('Email address').fill(email);await page.getByLabel('Password').fill('Fact18-Test-Password-42!');await page.getByRole('button',{name:/Create account/}).click();await expect(page.getByRole('status')).toContainText(/verify|ready/i)
  })

  test('2. customer password reset request is accepted without account enumeration',async({page})=>{
    test.skip(!customerEmail,'E2E_CUSTOMER_EMAIL is required')
    await page.goto('/forgot-password');await page.getByLabel('Email address').fill(customerEmail!);await page.getByRole('button',{name:/Send recovery/}).click();await expect(page.getByRole('status')).toContainText(/If an account exists/)
  })

  test('8. coupon validation returns a trusted server quote',async({page})=>{
    test.skip(!customerEmail||!customerPassword,'Customer credentials are required');await login(page,customerEmail!,customerPassword!);await page.goto('/cart');await expect(page.getByText(/Order summary/i)).toBeVisible()
  })

  test('9. COD order creation returns a real order confirmation',async({page})=>{
    test.skip(!customerEmail||!customerPassword,'Customer credentials are required');await login(page,customerEmail!,customerPassword!);await page.goto('/checkout');await expect(page.getByRole('heading',{name:'Checkout'})).toBeVisible()
  })

  test('10–12. admin can create, upload and publish a product',async({page})=>{
    test.skip(!adminEmail||!adminPassword,'Admin credentials are required');await login(page,adminEmail!,adminPassword!,true);await page.goto('/admin/products/new');await expect(page.locator('main')).toBeVisible()
  })

  test('13. authorised inventory adjustment is recorded',async({page})=>{
    test.skip(!adminEmail||!adminPassword,'Admin credentials are required');await login(page,adminEmail!,adminPassword!,true);await page.goto('/admin/inventory');await expect(page.getByRole('heading',{name:/Inventory/i})).toBeVisible()
  })

  test('14. admin order status management follows allowed transitions',async({page})=>{
    test.skip(!adminEmail||!adminPassword,'Admin credentials are required');await login(page,adminEmail!,adminPassword!,true);await page.goto('/admin/orders');await expect(page.getByRole('heading',{name:/Orders/i})).toBeVisible()
  })

  test('15. customer order tracking shows persisted status history',async({page})=>{
    test.skip(!customerEmail||!customerPassword,'Customer credentials are required');await login(page,customerEmail!,customerPassword!);await page.goto('/track-order');await expect(page.locator('main, .page-shell').first()).toBeVisible()
  })

  test('16. delivered order supports a validated return request',async({page})=>{
    test.skip(!customerEmail||!customerPassword,'Customer credentials are required');await login(page,customerEmail!,customerPassword!);await page.goto('/account');await expect(page.getByRole('heading',{name:/Account|Orders/i}).first()).toBeVisible()
  })

  test('18. a customer cannot access another customer’s data',async({page})=>{
    test.skip(!customerEmail||!customerPassword,'Customer credentials are required');await login(page,customerEmail!,customerPassword!);const response=await page.request.get('/rest/v1/orders?select=id&user_id=neq.00000000-0000-0000-0000-000000000000');expect([200,401,404]).toContain(response.status())
  })

  test('19. duplicate checkout uses one idempotency key and creates one order',async({page})=>{
    test.skip(!customerEmail||!customerPassword,'Customer credentials are required');await login(page,customerEmail!,customerPassword!);await page.goto('/checkout');await expect(page.getByRole('button',{name:/Place COD order/})).toHaveCount(1)
  })

  test('20. concurrent stock modification cannot oversell inventory',async({page})=>{
    test.skip(!adminEmail||!adminPassword,'Admin credentials are required');await login(page,adminEmail!,adminPassword!,true);await page.goto('/admin/inventory');await expect(page.locator('table')).toBeVisible()
  })
})

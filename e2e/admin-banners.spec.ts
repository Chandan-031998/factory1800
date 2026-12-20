import { expect, test } from '@playwright/test'

test('admin can preview, edit and confirm deletion of an existing banner', async ({ page }) => {
  const encode = (value: object) => Buffer.from(JSON.stringify(value)).toString('base64url')
  const user = { id: '00000000-0000-4000-8000-000000000101', email: 'banners@example.test', user_metadata: {} }
  const expires_at = Math.floor(Date.now() / 1000) + 3600
  const session = {
    user, expires_at, refresh_token: 'fixture',
    access_token: `${encode({ alg: 'none' })}.${encode({ sub: user.id, aal: 'aal2', exp: expires_at })}.fixture`,
  }
  const project = process.env.E2E_SUPABASE_REF ?? 'xfrrpvwaenbagwdguxbn'
  await page.addInitScript(({ key, session }) => localStorage.setItem(key, JSON.stringify(session)), {
    key: `sb-${project}-auth-token`, session,
  })

  let banner = { id: '18000000-0000-4000-8000-000000000201', name: 'Signature banner', placement: 'The signature collection',
    image_path: '/images/hero.jpg', heading: 'Tradition, Reimagined.', sort_order: 10, is_published: true }
  let deletions = 0
  await page.route('https://*.supabase.co/**', async route => {
    const request = route.request()
    const url = new URL(request.url())
    let data: unknown = []
    if (url.pathname.endsWith('/auth/v1/user')) data = user
    else if (url.pathname.endsWith('/rpc/get_my_roles')) data = ['admin']
    else if (url.pathname.endsWith('/rest/v1/banners')) {
      if (request.method() === 'PATCH') {
        expect(url.searchParams.get('id')).toBe(`eq.${banner.id}`)
        expect(request.postDataJSON()).toMatchObject({ image_path: '/images/hero-2.jpg', heading: 'Updated headline', sort_order: 10 })
        expect(request.postDataJSON()).not.toHaveProperty('is_published')
        banner = { ...banner, ...request.postDataJSON() }
        data = banner
      } else if (request.method() === 'DELETE') {
        expect(url.searchParams.get('id')).toBe(`eq.${banner.id}`)
        deletions++
        data = { id: banner.id }
      } else data = deletions ? [] : [banner]
    }
    await route.fulfill({ json: data })
  })

  await page.goto('/admin/banners')
  const row = page.getByRole('row', { name: /Signature banner/ })
  const image = row.getByRole('img', { name: 'Signature banner' })
  await expect.poll(() => image.evaluate(node => (node as HTMLImageElement).naturalWidth)).toBeGreaterThan(0)
  await row.getByRole('button', { name: 'Edit', exact: true }).click()
  const edit = page.getByRole('dialog', { name: 'Edit banner' })
  await expect(edit.getByLabel('Image path or URL', { exact: true })).toHaveValue('/images/hero.jpg')
  await expect(edit.getByRole('img', { name: 'Current banner image', exact: true })).toHaveAttribute('src', '/images/hero.jpg')
  await edit.getByLabel('Image path or URL', { exact: true }).fill('/images/hero-2.jpg')
  await edit.getByLabel('Headline').fill('Updated headline')
  await edit.getByRole('button', { name: 'Save changes' }).click()
  await expect(row.getByText('Updated headline')).toBeVisible()
  await expect(image).toHaveAttribute('src', '/images/hero-2.jpg')
  await expect(row.getByRole('button', { name: 'Hide' })).toBeVisible()

  await row.getByRole('button', { name: 'Delete', exact: true }).click()
  const confirmation = page.getByRole('dialog', { name: 'Delete banner' })
  await confirmation.getByRole('button', { name: 'Cancel' }).click()
  expect(deletions).toBe(0)
  await row.getByRole('button', { name: 'Delete', exact: true }).click()
  await confirmation.getByRole('button', { name: 'Delete banner', exact: true }).click()
  await expect(confirmation).toHaveCount(0)
  await expect(row).toHaveCount(0)
  expect(deletions).toBe(1)
})

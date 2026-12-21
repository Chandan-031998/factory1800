import { describe, expect, it } from 'vitest'
import { adminLanding, canOpenAdminPath } from './adminAccess'

describe('scoped admin navigation', () => {
  it('permits warehouse routes and keeps financial and vendor routes separate', () => {
    const access = {roles:['warehouse_staff'],permissions:['orders.manage'],allowed:true}
    expect(adminLanding(access)).toBe('/admin/orders')
    expect(canOpenAdminPath(access,'/admin/orders/example')).toBe(true)
    expect(canOpenAdminPath(access,'/admin/returns')).toBe(true)
    expect(canOpenAdminPath(access,'/admin/payments')).toBe(false)
    expect(canOpenAdminPath(access,'/admin/vendors/orders')).toBe(false)
  })

  it('does not admit customers or grant report-only staff order access', () => {
    const customer = {roles:['customer'],permissions:[],allowed:false}
    const reporter = {roles:['reporting_staff'],permissions:['reports.read'],allowed:true}
    expect(canOpenAdminPath(customer,'/admin/profile')).toBe(false)
    expect(canOpenAdminPath(reporter,'/admin/dashboard')).toBe(true)
    expect(canOpenAdminPath(reporter,'/admin/orders')).toBe(false)
  })
})

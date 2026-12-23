export type AdminAccess = { roles: string[]; permissions: string[]; allowed: boolean }

const routePermissions: Record<string, string[]> = {
  dashboard:['reports.read'], reports:['reports.read'],
  products:['catalog.manage'], categories:['catalog.manage'], subcategories:['catalog.manage'],
  catalog:['catalog.manage'], collections:['catalog.manage'], inventory:['catalog.manage','inventory.manage'],
  'complete-look':['catalog.manage'], looks:['catalog.manage'],
  orders:['orders.manage'], returns:['orders.manage','support.manage'], customers:['support.manage'],
  banners:['content.manage'], content:['content.manage'], coupons:['marketing.manage'], marketing:['marketing.manage'],
  reviews:['marketing.manage','support.manage'], newsletters:['marketing.manage'],
  enquiries:['support.manage'], support:['support.manage'], 'audit-logs':['audit.read'], audit:['audit.read'],
}

export function canOpenAdminPath(access: AdminAccess, pathname: string) {
  if (!access.allowed) return false
  if (access.roles.includes('admin')) return true
  const section = pathname.split('/')[2]
  if (section === 'logistics') {
    const area=pathname.split('/')[3]
    if (area==='returns') return access.permissions.some(permission=>permission==='orders.manage'||permission==='support.manage')
    if (['partners','locations','rates','settings','same-day'].includes(area))return access.permissions.includes('settings.manage')
    if (area==='settlements'||area==='riders') return false
    return access.permissions.includes('orders.manage')
  }
  if (section === 'profile') return true
  return routePermissions[section]?.some(permission => access.permissions.includes(permission)) ?? false
}

export function adminLanding(access: AdminAccess) {
  if (access.roles.includes('admin')) return '/admin/dashboard'
  const section=Object.keys(routePermissions).find(section=>canOpenAdminPath(access,`/admin/${section}`))
  return section ? `/admin/${section}` : '/admin/profile'
}

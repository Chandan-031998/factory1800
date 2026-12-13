import { QueryClient } from '@tanstack/react-query'
import { describe, expect, it } from 'vitest'
import { productKeys } from '../../hooks/useCatalog'
import { seedStorefront } from './bootstrap'
import { collectionQuery } from './collection-query.mjs'

describe('storefront reload data', () => {
  it('shows the published page while fetching current data, without using it for a different filter', () => {
    const client = new QueryClient()
    const options = collectionQuery('/jewellery')
    const data = { total: 6, page: 1, pageSize: 24, items: [{ id: 'piece-one' }] }
    const payload = JSON.stringify({
      path: '/jewellery', listings: [{ options, data }],
      navigation: [{ label: 'Jewellery', url: '/jewellery', parent_id: null }],
    })

    seedStorefront(client, payload, '/jewellery/')

    const key = productKeys.search(options)
    expect(client.getQueryData(key)).toEqual(data)
    expect(client.getQueryState(key)?.dataUpdatedAt).toBe(1)
    expect(client.getQueryData(['navigation'])).toHaveLength(1)
    expect(client.getQueryData(productKeys.search(collectionQuery('/jewellery', new URLSearchParams('sort=low'))))).toBeUndefined()
    expect(client.getQueryData(productKeys.search(collectionQuery('/sarees')))).toBeUndefined()
  })

  it('ignores data for another route or a damaged snapshot', () => {
    const client = new QueryClient()
    seedStorefront(client, '{', '/jewellery')
    seedStorefront(client, JSON.stringify({ path: '/products/example', product: { slug: 'example' } }), '/jewellery')
    expect(client.getQueryData(productKeys.detail('example'))).toBeUndefined()
  })
})

import { describe, expect, it } from 'vitest'
import { config, headFields, makeMetadata, makeSchema, productDescription, safeImage } from './metadata.mjs'

describe('storefront metadata', () => {
  it('uses the production hostname and connected homepage identity', () => {
    const metadata = makeMetadata('/')
    expect(metadata.canonical).toBe('https://shopfactory1800.com/')
    expect(metadata.title).toBe('Factory1800 by Arha Groups | Sarees & Ethnic Wear')
    expect(headFields(metadata)['og:image:width']).toBe('1200')
    const schema = JSON.stringify(makeSchema(metadata))
    expect(schema).toContain('https://shopfactory1800.com/#website')
    expect(schema).toContain(config.legalName)
    expect(schema).toContain(config.instagram)
    expect(schema).not.toContain('https://factory1800.com')
  })

  it('keeps private and filtered paths out of the index', () => {
    for (const path of ['/admin/settings/seo','/seller/custom-orders','/wishlist','/search']) {
      const metadata = makeMetadata(path)
      expect(metadata.robots).toContain('noindex')
      expect(makeSchema(metadata)).toBeNull()
    }
    expect(makeMetadata('/sarees',{noindex:true}).canonical).toBe('https://shopfactory1800.com/sarees')
  })

  it('uses the in-stock variant price and omits ratings and unsupported images', () => {
    const product = {
      name:'Silk saree',description:'<p>A silk saree for celebrations.</p>',fabric:'Silk',colour:'Burgundy',
      price:100,available:true,images:['/images/product-1.jpg'],
      variants:[{price:100,sku:'A',available:false},{price:120,sku:'B',available:true}],
    }
    const description = productDescription(product)
    const metadata = makeMetadata('/products/silk-saree',{ heading:product.name, description })
    const schema = JSON.stringify(makeSchema(metadata,{product}))
    expect(description).not.toMatch(/<[^>]+>/)
    expect(schema).toContain('"sku":"B"')
    expect(schema).toContain('"price":120')
    expect(schema).toContain('https://schema.org/InStock')
    expect(schema).not.toContain('aggregateRating')
    expect(safeImage('https://factory1800.com/logo.png')).toBe(config.origin+config.socialImage)
  })
})

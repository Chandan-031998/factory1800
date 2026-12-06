import { describe, expect, it } from 'vitest'
import { formatPrice } from './format'
import { razorpayProvider } from '../services/payments'
import { shiprocketProvider } from '../services/shippingProvider'

describe('production-safe utilities',()=>{
  it('formats INR without changing the underlying amount',()=>{
    expect(formatPrice(2999)).toContain('2,999')
  })
  it('keeps Razorpay disabled until server verification is configured',async()=>{
    await expect(razorpayProvider.createPayment('test-order')).rejects.toThrow('not configured')
    await expect(razorpayProvider.verifyPayment({})).rejects.toThrow('not configured')
  })
  it('keeps Shiprocket disabled until provider credentials are configured',async()=>{
    await expect(shiprocketProvider.createShipment('test-order')).rejects.toThrow('not configured')
    await expect(shiprocketProvider.cancelShipment('test-order')).rejects.toThrow('not configured')
  })
})

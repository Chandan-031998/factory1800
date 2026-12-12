import { describe, expect, it } from 'vitest'
import { captureEvent, verifyWebhook } from '../../../supabase/functions/studio-payments/webhook'

const id='d3300000-0000-4000-8000-000000000019'
const captured={event:'payment_link.paid',payload:{
  payment_link:{entity:{id:'plink_test',status:'paid',reference_id:id,amount:55000,amount_paid:55000}},
  payment:{entity:{id:'pay_test',status:'captured',amount:55000,currency:'INR'}},
}}

describe('Studio Razorpay event verification',()=>{
  it('verifies the raw signed body and rejects changed bytes',async()=>{
    const secret='unit-test-webhook-secret'
    const encode=new TextEncoder()
    const raw=encode.encode(JSON.stringify(captured))
    const key=await crypto.subtle.importKey('raw',encode.encode(secret),{name:'HMAC',hash:'SHA-256'},false,['sign'])
    const signature=Array.from(new Uint8Array(await crypto.subtle.sign('HMAC',key,raw)),byte=>byte.toString(16).padStart(2,'0')).join('')
    expect(await verifyWebhook(raw,signature,secret)).toBe(true)
    expect(await verifyWebhook(encode.encode(JSON.stringify(captured,null,2)),signature,secret)).toBe(false)
    expect(await verifyWebhook(raw,signature,'another-test-secret')).toBe(false)
  })

  it('passes only matching captured and terminal financial events to reconciliation',()=>{
    expect(captureEvent(captured,'event-test')).toMatchObject({event_type:'captured',attempt:id,amount:55000,transaction_ref:'pay_test'})
    const incorrect=structuredClone(captured)
    incorrect.payload.payment.entity.amount=20000
    expect(captureEvent(incorrect,'event-bad-amount')).toBeNull()
    incorrect.payload.payment.entity.status='failed'
    expect(captureEvent(incorrect,'event-failed')).toBeNull()
    expect(captureEvent({event:'refund.processed',payload:{refund:{entity:{id:'rfnd_test',status:'processed',amount:100,
      currency:'INR',payment_id:'pay_test'}}}},'event-refund')).toMatchObject({event_type:'refund',original_ref:'pay_test',amount:100})
  })
})

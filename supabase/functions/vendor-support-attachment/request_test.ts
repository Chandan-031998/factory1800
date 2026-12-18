import assert from 'node:assert/strict'
import { supportAttachment, type SupportSigning } from './request.ts'

const ticket = 'a5500000-0000-4000-8000-000000000001'
const attachment = 'a5500000-0000-4000-8000-000000000002'
const original = { path:'private/internal/object.png', filename:'Original.png', mime_type:'image/png', size_bytes:127 }
const request = (data:object={ticket_id:ticket,attachment_id:attachment},auth = true) => new Request('http://local/support',{
  method:'POST',headers: auth ? {Authorization:'Bearer verified-fixture'} : {},body:JSON.stringify(data),
})
const fixture = (): SupportSigning => ({
  authenticate: async () => ({id:'user',aal:'aal2'}),
  resolve: async () => original,
  sign: async () => 'https://example.test/short-lived',
})
Deno.test('signs the scoped object for 60 seconds and returns no standalone path',async () => {
  let signed = false
  const result = await supportAttachment(request(),{...fixture(),sign:async (file,download,ttl) => {
    assert.equal(file,original)
    assert.equal(download,false)
    assert.equal(ttl,60)
    signed = true
    return 'https://example.test/short-lived'
  }})
  assert.equal(result.headers.get('Cache-Control'),'private, no-store')
  assert.equal(result.status,200)
  assert.deepEqual(await result.json(),{signed_url:'https://example.test/short-lived',expires_in:60,mime_type:'image/png',filename:'Original.png'})
  assert.equal(signed,true)
})
Deno.test('denies anonymous, invalid identity and request attempts to choose a path',async () => {
  const never = {...fixture(),resolve:async () => {throw new Error('must not resolve')}}
  assert.equal((await supportAttachment(request(undefined,false),never)).status,401)
  assert.equal((await supportAttachment(request(),{...never,authenticate:async () => null})).status,401)
  assert.equal((await supportAttachment(request({ticket_id:ticket,attachment_id:attachment,path:'unscoped'}),never)).status,400)
})
Deno.test('returns a generic denial and withholds signing if ownership lookup fails',async () => {
  const result = await supportAttachment(request(),{...fixture(),resolve:async () => null,sign:async () => {throw new Error('must not sign')}})
  assert.equal(result.status,404)
  assert.deepEqual(await result.json(),{error:'Attachment unavailable'})
})
Deno.test('serves PDF files as downloads and conceals internal failures',async () => {
  const result = await supportAttachment(request(),{...fixture(),resolve:async () => ({...original,mime_type:'application/pdf'}),
    sign:async (_original,download) => {assert.equal(download,true);return 'https://example.test/pdf'}})
  assert.equal(result.status,200)
  const failed = await supportAttachment(request(),{...fixture(),sign:async () => {throw new Error(original.path)}})
  assert.equal(failed.status,503)
  assert.deepEqual(await failed.json(),{error:'Attachment service unavailable'})
})

import { datasetOriginal } from './request.ts'

const id = '00000000-0000-4000-8000-000000000001'
const request = (body:unknown, auth=true)=>new Request('https://local.invalid/',{
  method:'POST',headers:auth?{Authorization:'Bearer fixture'}:{},body:JSON.stringify(body),
})
const location={bucket:'private',path:'raw/object',mime_type:'image/png'}
const access={
  authenticate:async()=>({id,aal:'aal2'}),
  resolve:async()=>location,
  fetchObject:async()=>new Response(new Uint8Array([1,2,3])),
}
function equal(actual:unknown,expected:unknown) {
  if (actual!==expected) throw new Error(`Expected ${expected}, got ${actual}`)
}
Deno.test('Original bytes pass through without a Storage locator',async()=>{
  const response=await datasetOriginal(request({media_id:id}),access)
  equal(response.status,200)
  equal(response.headers.get('location'),null)
  equal(response.headers.get('x-media-type'),'image/png')
  equal(response.headers.get('cache-control'),'private, no-store')
  equal(Array.from(new Uint8Array(await response.arrayBuffer())).join(','),'1,2,3')
})
Deno.test('Bearer, AAL2, opaque media ID and accessible object are required',async()=>{
  equal((await datasetOriginal(request({media_id:id},false),access)).status,401)
  equal((await datasetOriginal(request({media_id:id,path:'raw/object'}),access)).status,400)
  equal((await datasetOriginal(request({media_id:id}),{...access,authenticate:async()=>({id,aal:'aal1'})})).status,404)
  equal((await datasetOriginal(request({media_id:id}),{...access,resolve:async()=>null})).status,404)
  equal((await datasetOriginal(request({media_id:id}),{...access,fetchObject:async()=>new Response(null,{status:404})})).status,404)
})

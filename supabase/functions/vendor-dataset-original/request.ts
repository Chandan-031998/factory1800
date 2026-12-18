const headers = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, x-client-info, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Access-Control-Expose-Headers': 'x-media-type',
  'Cache-Control': 'private, no-store',
  'X-Content-Type-Options': 'nosniff',
}
const uuid = /^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i
const allowed = new Set(['image/jpeg','image/png','image/webp','image/avif','video/mp4','video/webm'])
const failure = (status: number) => Response.json({error:'Original media unavailable'},{status,headers})
type Identity = {id:string;aal:string}
type Location = {bucket:string;path:string;mime_type:string}
type Access = {
  authenticate(token:string):Promise<Identity|null>
  resolve(media_id:string,identity:Identity):Promise<Location|null>
  fetchObject(location:Location, signal:AbortSignal):Promise<Response>
}

export async function datasetOriginal(request:Request, access:Access) {
  if (request.method==='OPTIONS') return new Response(null,{status:204,headers})
  if (request.method!=='POST') return failure(405)
  const token = request.headers.get('Authorization')?.match(/^Bearer (\S+)$/i)?.[1]
  if (!token) return failure(401)
  const body = await request.json().catch(()=>null)
  if (!body || typeof body!=='object' || Object.keys(body).length!==1 || typeof body.media_id!=='string' || !uuid.test(body.media_id)) {
    return failure(400)
  }
  try {
    const identity = await access.authenticate(token)
    if (!identity) return failure(401)
    if (identity.aal!=='aal2') return failure(404)
    const location = await access.resolve(body.media_id,identity)
    if (!location || !allowed.has(location.mime_type)) return failure(404)
    const original = await access.fetchObject(location,request.signal)
    if (!original.ok || !original.body) return failure(original.status>=500 ? 503 : 404)
    return new Response(original.body,{headers:{...headers,'Content-Type':'application/octet-stream','X-Media-Type':location.mime_type}})
  } catch {
    return failure(503)
  }
}

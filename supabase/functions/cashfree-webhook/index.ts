import { authenticatedEvent, CashfreeError, cashfreeAdapter } from '../_shared/cashfree.ts'
import { clients, config, reconcile, value } from '../_shared/cashfree-server.ts'

const maxBodyBytes=65536

async function readEventBytes(request:Request){
  const reader=request.body?.getReader()
  if(!reader)return new Uint8Array()
  const bytes=new Uint8Array(maxBodyBytes)
  let offset=0
  try {
    for(;;){
      const chunk=await reader.read()
      if(chunk.done)return bytes.subarray(0,offset)
      if(offset+chunk.value.length>maxBodyBytes){
        await reader.cancel()
        throw new CashfreeError(413)
      }
      bytes.set(chunk.value,offset)
      offset+=chunk.value.length
    }
  } finally {reader.releaseLock()}
}

Deno.serve(async request=>{
  if(request.method!=='POST')return new Response(null,{status:405})
  const runtime=config()
  if(!runtime)return new Response(null,{status:503})
  if(Number(request.headers.get('content-length'))>maxBodyBytes)return new Response(null,{status:413})
  try {
    const raw=await readEventBytes(request)
    const event=await authenticatedEvent(raw,request.headers,runtime.secret)
    if(!event)return new Response(null,{status:401})
    if(event.ignored)return new Response(null,{status:204})
    const {admin}=clients()
    const args={merchant:event.merchant,event_id:event.eventId,event_type:event.type}
    if(value(await admin.rpc('cashfree_receive_event',args)))return new Response(null,{status:204})
    const intent=value(await admin.from('cashfree_intents').select('order_id').eq('merchant_id',event.merchant).maybeSingle())
    if(intent)await reconcile(admin,cashfreeAdapter(runtime),event.merchant,undefined,event)
    else await admin.rpc('cashfree_verify_order',{merchant:event.merchant,remote:{},attempts:[]}).then(value)
    value(await admin.rpc('cashfree_receive_event',{...args,finished:true}))
    return new Response(null,{status:204})
  } catch(error) {
    if(error instanceof CashfreeError&&error.status===413)return new Response(null,{status:413})
    return new Response(null,{status:error instanceof SyntaxError||(error instanceof CashfreeError&&error.status===400)?400:503})
  }
})

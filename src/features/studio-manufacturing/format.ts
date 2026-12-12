import { stages } from './api'

export const stageName = (value:string) => stages.find(([key])=>key===value)?.[1] ?? value.replaceAll('_',' ')
export const readField = (form:FormData, key:string) => String(form.get(key)??'').trim()
export const parseList = (value:string) => [...new Set(value.split(/[,\n]/).map(part=>part.trim()).filter(Boolean))]
export const today = () => new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Kolkata',year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date())
export function safeTracking(value:string|null|undefined) {
  if(!value)return null
  try { const url=new URL(value); return url.protocol==='https:' ? url.href : null } catch { return null }
}

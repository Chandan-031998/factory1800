export function storefrontLink(value:unknown,allowLocal=true):string|null {
  if (typeof value!=='string'||!value||/[\s\\]/u.test(value)||[...value].some(character=>character.charCodeAt(0)<32||character.charCodeAt(0)===127)) return null
  if (allowLocal&&value.startsWith('/')&&!value.startsWith('//')) return value
  try {
    const url=new URL(value)
    return url.protocol==='https:'&&!url.username&&!url.password?url.href:null
  } catch {
    return null
  }
}

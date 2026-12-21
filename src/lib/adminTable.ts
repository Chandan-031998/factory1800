export const adminPageSize=50

export type ResultPage<T>={rows:T[];count:number}

export async function allPages<T extends {id:string}>(load:(page:number)=>Promise<ResultPage<T>>) {
  const first=await load(1)
  const rows=[...first.rows]
  for(let page=2;rows.length<first.count;page+=1) {
    const next=await load(page)
    if (!next.rows.length||next.count!==first.count) throw new Error('Records changed during export. Try again.')
    rows.push(...next.rows)
  }
  if(new Set(rows.map(row=>row.id)).size!==first.count) throw new Error('Records changed during export. Try again.')
  return rows
}

export function csvCell(value:unknown) {
  let text=value==null?'':typeof value==='object'?JSON.stringify(value):String(value)
  if (typeof value==='string'&&(/^[\s\uFEFF]*[=+@-]/u.test(text)||/^[\t\r\n]/u.test(text))) text="'"+text
  return `"${text.replaceAll('"','""')}"`
}

export function downloadAdminCsv(filename:string,headers:string[],rows:unknown[][]) {
  const csv=[headers,...rows].map(row=>row.map(csvCell).join(',')).join('\r\n')
  const url=URL.createObjectURL(new Blob(['\uFEFF',csv],{type:'text/csv;charset=utf-8'}))
  const anchor=document.createElement('a')
  anchor.href=url
  anchor.download=filename
  anchor.click()
  setTimeout(()=>URL.revokeObjectURL(url),0)
}

export function parseCatalogueCsv(input:string) {
  const rows:string[][]=[]
  let row:string[]=[],field='',quoted=false
  const source=input.replace(/^\uFEFF/,'')
  for(let index=0;index<source.length;index+=1) {
    const char=source[index]
    if(char==='"') {
      if(quoted&&source[index+1]==='"'){field+='"';index+=1}
      else if(quoted||field==='')quoted=!quoted
      else throw new Error('Invalid CSV quotes.')
    } else if(!quoted&&char===',') {
      row.push(field.trim());field=''
    } else if(!quoted&&(char==='\r'||char==='\n')) {
      if(char==='\r'&&source[index+1]==='\n')index+=1
      row.push(field.trim());if(row.some(Boolean))rows.push(row)
      row=[];field=''
    } else field+=char
  }
  if(quoted)throw new Error('An opening CSV quote has no closing quote.')
  row.push(field.trim());if(row.some(Boolean))rows.push(row)
  const headers=rows.shift()??[]
  if(new Set(headers).size!==headers.length||!headers.includes('name')||!headers.includes('category_slug')) {
    throw new Error('CSV must include unique name and category_slug columns.')
  }
  return rows.map((values,index)=>{
    if(values.length!==headers.length)throw new Error(`CSV row ${index+2} has the wrong number of columns.`)
    return Object.fromEntries(headers.map((header,column)=>[header,values[column]]))
  })
}

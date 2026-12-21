import { describe, expect, it } from 'vitest'
import { allPages, csvCell, parseCatalogueCsv } from './adminTable'
import { storefrontLink } from './storefrontLink'

describe('administration exports and content links',()=>{
  it('collects more than one gateway page and rejects changing counts',async()=>{
    const rows=Array.from({length:607},(_,index)=>({id:String(index)}))
    expect(await allPages(async page=>({count:rows.length,rows:rows.slice((page-1)*50,page*50)}))).toEqual(rows)
    await expect(allPages(async page=>({count:page===1?2:3,rows:[{id:String(page)}]}))).rejects.toThrow('Records changed')
  })
  it('keeps spreadsheet formulas inert without treating numeric amounts as text',()=>{
    expect(csvCell(' \t=HYPERLINK("https://example.test")')).toBe('"\' \t=HYPERLINK(""https://example.test"")"')
    expect(csvCell('+91 123')).toBe('"\'+91 123"')
    expect(csvCell(-50)).toBe('"-50"')
  })
  it('accepts quoted commas and multiline descriptions in drafts',()=>{
    expect(parseCatalogueCsv('name,category_slug,description\r\n"Silk, blue",sarees,"first\nsecond"')).toEqual([
      {name:'Silk, blue',category_slug:'sarees',description:'first\nsecond'},
    ])
  })
  it('limits content links to local paths and credential-free HTTPS',()=>{
    expect(storefrontLink('/sarees')).toBe('/sarees')
    expect(storefrontLink('https://courier.example.test/one',false)).toBe('https://courier.example.test/one')
    for(const url of ['javascript:alert(0)','//example.test','https://name@carrier.example.test','/\\example.test']){
      expect(storefrontLink(url)).toBeNull()
    }
  })
})

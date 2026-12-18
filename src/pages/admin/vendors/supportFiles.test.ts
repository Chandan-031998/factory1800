import { describe,expect,it } from 'vitest'
import type { SupportConfig } from '../../../services/vendorSupport'
import { supportFileError } from './supportFiles'

const config: SupportConfig = { categories:{},related_types:{},priorities:[],states:[],attachment_max_count:4,
  attachment_max_bytes:5*1024*1024,attachment_mime_types:['image/jpeg','image/png','image/webp','application/pdf'] }

describe('support attachments',() => {
  it('accepts bounded files of authorized types',() => {
    expect(supportFileError([new File(['image'],'evidence.png',{type:'image/png'}),new File(['pdf'],'note.pdf',{type:'application/pdf'})],config)).toBe('')
  })
  it('rejects empty, oversized, unsupported and excess files',() => {
    const valid = new File(['image'],'image.png',{type:'image/png'})
    expect(supportFileError(Array.from({length:5},() => valid),config)).toContain('up to 4')
    expect(supportFileError([new File([],'empty.png',{type:'image/png'})],config)).toContain('empty')
    expect(supportFileError([new File([new Uint8Array(5242881)],'big.pdf',{type:'application/pdf'})],config)).toContain('5 MiB')
    expect(supportFileError([new File(['data'],'vector.svg',{type:'image/svg+xml'})],config)).toContain('JPEG')
  })
})

import { useQuery } from '@tanstack/react-query'
import { Button } from '../common/Button'
import { SectionHeading } from '../common/SectionHeading'
import { ProductRow } from './ProductRow'
import { useProducts, useProductsByIds } from '../../hooks/useCatalog'
import { contentService } from '../../services/content'
import { storefrontLink } from '../../lib/storefrontLink'

function nonblank(value:unknown) {
  return typeof value==='string'?value.trim():undefined
}

export function ManagedHomeSections() {
  const sections=useQuery({queryKey:['homepage-sections'],queryFn:contentService.sections})
  return sections.data?.map(section=>{
    const heading=nonblank(section.heading)
    const data=section.content
    if(!heading||!data||typeof data!=='object'||Array.isArray(data)) return null
    const copy=nonblank(data.copy)
    if(section.section_type==='collection'&&nonblank(data.collection)) {
      return <ManagedCollection key={section.id} title={heading} copy={copy} collection={String(data.collection)}/>
    }
    if(section.section_type==='featured'&&Array.isArray(data.product_ids)) {
      const ids=data.product_ids.filter((id):id is string=>typeof id==='string'&&/^[0-9a-f-]{36}$/i.test(id)).slice(0,12)
      return <ManagedProducts key={section.id} title={heading} copy={copy} ids={ids}/>
    }
    if(section.section_type==='promotion') {
      const href=storefrontLink(data.link_url)
      const label=nonblank(data.link_label)
      return <section className="section shell" key={section.id}>
        <SectionHeading title={heading} copy={copy}/>
        {href&&label&&(href.startsWith('/')?<Button to={href}>{label}</Button>:<a className="button button--outline" href={href}>{label}</a>)}
      </section>
    }
    return null
  })
}

function ManagedCollection({title,copy,collection}:{title:string;copy?:string;collection:string}) {
  const results=useProducts({collection,pageSize:12})
  return results.data?.items.length?<ProductRow title={title} copy={copy} products={results.data.items}/>:null
}

function ManagedProducts({title,copy,ids}:{title:string;copy?:string;ids:string[]}) {
  const items=useProductsByIds(ids)
  const products=ids.flatMap(id=>items.data?.find(product=>product.id===id)??[])
  return products.length?<ProductRow title={title} copy={copy} products={products}/>:null
}

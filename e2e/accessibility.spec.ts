import { expect, test } from '@playwright/test'
import axe from 'axe-core'

for(const route of ['/','/products','/login']){
  test(`no serious or critical automated accessibility violations on ${route}`,async({page})=>{
    await page.goto(route)
    await expect(page.getByText('Preparing the edit…')).toBeHidden()
    await page.waitForTimeout(350)
    await page.addScriptTag({content:axe.source})
    const violations=await page.evaluate(async()=>{
      const result=await (window as typeof window&{axe:typeof axe}).axe.run(document,{resultTypes:['violations']})
      return result.violations.filter((item)=>item.impact==='serious'||item.impact==='critical').map((item)=>({id:item.id,impact:item.impact,targets:item.nodes.map((node)=>node.target)}))
    })
    expect(violations).toEqual([])
  })
}

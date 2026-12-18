import { describe, expect, it } from 'vitest'
import type { SettlementStatement } from '../../../services/catalogSettlements'
import { settlementCsv } from './settlementFiles'

const statement: SettlementStatement = {
  id:'settlement-fixture',reference:'settlement-fixture',vendor_id:'vendor-fixture',vendor_name:'=Bogus("formula")',
  cycle_start:'2026-12-11',cycle_end:'2026-12-15',status:'completed',currency:'INR',revision:2,question_open:false,allowed_actions:[],
  gross_paise:'20010',deductions_paise:'25',payable_paise:'19985',confirmed_paise:'19985',remaining_paise:'0',payment_date:'2026-12-18',
  payment_method:'bank_transfer',payment_reference:'UTR-1234',bank_confirmed_at:'2026-12-18T12:00:00Z',company:{},vendor_contact:null,
  history:[], invoices:[], lines:[{ id:'line',type:'earning',amount_paise:'20010',order_id:'order',order_reference:'FUL-1',
    customer_order_reference:'ORDER-1',items:[{item_id:'item',quantity:2,unit_paise:10005,name:'Saree',variant:null}],snapshot:true,date:'2026-12-15',reason:null }],
}

describe('authorized settlement downloads', () => {
  it('escapes formula prefixes and preserves exact quantities and paise', () => {
    const csv = settlementCsv(statement)
    expect(csv).toContain(`"'=Bogus(""formula"")"`)
    expect(csv).toContain('"Saree","2","₹100.05"')
    expect(csv).toContain('"Net payable","₹199.85"')
  })

  it('limits payment advice to settlement and confirmed payment information', () => {
    const csv = settlementCsv(statement,true)
    expect(csv).toContain('"Payment reference","UTR-1234"')
    expect(csv).toContain('"Remaining balance","₹0.00"')
    expect(csv).not.toContain('FUL-1')
  })
})

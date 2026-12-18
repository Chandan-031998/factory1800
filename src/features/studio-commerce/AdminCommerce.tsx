import { Link } from 'react-router-dom'
import { useState, type FormEvent, type ReactNode } from 'react'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { AdminHeader, AdminSection, ErrorText } from '../studio-management/shared'
import { money, paise, todayInIndia } from '../studio-management/format'
import { useTask } from '../studio-management/useTask'
import { readField } from '../studio-manufacturing/format'
import { commerceKey, download, studioCommerce, type CommerceSettings, type ReportRow } from './api'
import './commerce.css'

const columns = [
  ['order_value','Order value'],['collected','Collected'],['outstanding','Customer outstanding'],
  ['revenue','Revenue excluding tax'],['manufacturing','Factory manufacturing'],['vendor_cost','Vendor cost'],
  ['materials','Factory materials'],['packaging','Packaging'],['shipping','Shipping'],['other','Other costs'],
  ['discounts','Discounts'],['refunds','Refunds'],['vendor_payable','Vendor payable'],['vendor_paid','Vendor payments'],
  ['unpaid_vendor','Vendor outstanding'],['gross_profit','Gross profit'],['margin_pct','Margin (%)'],
] as const satisfies readonly [keyof ReportRow,string][]

function csvCell(value:string|number|null) {
  const text=String(value??'')
  const safe=typeof value==='string'&&/^\s*[=+\-@\t\r]/.test(value)?`'${text}`:text
  return `"${safe.replaceAll('"','""')}"`
}
export default function FinancialReports() {
  const today=todayInIndia()
  const [filters,setFilters]=useState({from:`${today.slice(0,7)}-01`,to:today,group:'day'})
  const report=useQuery({queryKey:[...commerceKey,'report',filters],queryFn:()=>studioCommerce.report(filters.from,filters.to,filters.group),retry:false})
  const rows=report.data??[]
  function exportReport() {
    const fields=[['Period or group',...columns.map(([key,label])=>key==='margin_pct'?label:`${label} (INR)`)],
      ...rows.map(row=>[row.label,...columns.map(([key])=>key==='margin_pct'?row[key]:row[key]/100)])]
    download(new Blob(['\ufeff',fields.map(row=>row.map(csvCell).join(',')).join('\r\n')],{type:'text/csv;charset=utf-8'}),`studio-finances-${filters.from}-${filters.to}.csv`)
  }
  return <div className="studio-financial-report">
    <AdminHeader title="Custom Studio finances"/>
    <AdminSection title="Financial activity">
      <form className="studio-management-form studio-report-controls" onSubmit={event=>{
        event.preventDefault()
        const data=new FormData(event.currentTarget)
        setFilters({from:readField(data,'from'),to:readField(data,'to'),group:readField(data,'group')})
      }}><div className="studio-management-fields">
        <label>From<input name="from" type="date" required defaultValue={filters.from}/></label>
        <label>Through<input name="to" type="date" required defaultValue={filters.to}/></label>
        <label>Group by<select name="group" defaultValue={filters.group}>
          <option value="day">Day</option><option value="month">Month</option><option value="year">Year</option>
          <option value="category">Category</option><option value="product">Product</option><option value="vendor">Vendor</option>
        </select></label></div>
        <div className="studio-management-actions"><button type="submit" className="admin-button primary">Run report</button>
          {rows.length>0&&<><button type="button" className="admin-button" onClick={exportReport}>Download CSV</button>
            <button type="button" className="admin-button" onClick={()=>window.print()}>Print or save PDF</button></>}</div>
      </form>
      <p>{filters.from} to {filters.to} · Revenue is recognised on delivery. Receipts, refunds, vendor payments and actual Factory1800 costs use their transaction dates.
        Outstanding and payable figures show current balances for orders confirmed in this range.</p>
      {report.isPending&&<p role="status">Loading financial activity…</p>}
      <ErrorText error={report.error}/>
      {report.isSuccess&&!rows.length&&<p>No financial activity for this period.</p>}
      {rows.length>0&&<div className="admin-table-wrap"><table className="admin-table studio-report-table">
        <thead><tr><th scope="col">Period or group</th>{columns.map(([key,label])=><th scope="col" key={key}>{label}</th>)}</tr></thead>
        <tbody>{rows.map(row=><tr key={row.label}><th scope="row">{row.label}</th>
          {columns.map(([key])=><td key={key}>{key==='margin_pct'?row[key]==null?'—':`${row[key]}%`:money(row[key])}</td>)}</tr>)}</tbody>
      </table></div>}
    </AdminSection>
    <OutstandingSettlements/>
  </div>
}

function OutstandingSettlements() {
  const [page,setPage]=useState(0)
  const list=useQuery({queryKey:[...commerceKey,'outstanding',page],queryFn:()=>studioCommerce.vendorOutstanding(page),retry:false})
  const rows=list.data??[]
  return <div className="studio-report-controls"><AdminSection title="Outstanding vendor settlements">
    {list.isLoading&&<p role="status">Loading settlements…</p>}
    <ErrorText error={list.error}/>
    {list.isSuccess&&!rows.length&&<p>No outstanding settlements on this page.</p>}
    {rows.length>0&&<div className="admin-table-wrap"><table className="admin-table">
      <thead><tr><th scope="col">Custom order</th><th scope="col">Vendor</th><th scope="col">Payable</th>
        <th scope="col">Paid</th><th scope="col">Outstanding</th></tr></thead>
      <tbody>{rows.slice(0,25).map(row=><tr key={row.request_id}>
        <td><Link className="text-link" to={`/admin/custom-studio/requests/${row.request_id}?tab=production`}>{row.order_reference}</Link></td>
        <td>{row.vendor}</td><td>{money(row.payable)}</td><td>{money(row.paid)}</td><td>{money(row.outstanding)}</td>
      </tr>)}</tbody>
    </table></div>}
    {(page>0||rows.length>25)&&<div className="studio-management-actions">
      <button type="button" className="admin-button" onClick={()=>setPage(value=>value-1)} disabled={page===0}>Previous settlements</button>
      <button type="button" className="admin-button" onClick={()=>setPage(value=>value+1)} disabled={rows.length<26}>Next settlements</button>
    </div>}
  </AdminSection></div>
}

const fileTypes = [
  ['image/jpeg','JPEG'],['image/png','PNG'],['image/webp','WebP'],['application/pdf','PDF'],
] as const

export function CommerceSettingsPanel() {
  const client=useQueryClient()
  const settings=useQuery({queryKey:[...commerceKey,'settings'],queryFn:()=>studioCommerce.settings(),retry:false})
  const {busy,error,run}=useTask()
  const [message,setMessage]=useState('')
  async function save(payload:Parameters<typeof studioCommerce.settings>[0]) {
    setMessage('')
    const next=await studioCommerce.settings(payload)
    client.setQueryData([...commerceKey,'settings'],next)
    await client.invalidateQueries({queryKey:[...commerceKey,'policy']})
    setMessage('Settings saved.')
  }
  function submit(event:FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const fields=new FormData(event.currentTarget)
    void run(()=>save({email_notifications:fields.has('email'),minimum_order_quantity:Number(readField(fields,'minimum')),max_bytes:Number(readField(fields,'max'))*1024*1024,allowed_types:fields.getAll('mime').map(String),
      cancellation_policy:readField(fields,'cancellation'),refund_policy:readField(fields,'refund'),cancellation_limit:readField(fields,'cutoff'),
      vendor_balance_gate:readField(fields,'settlement')}))
  }
  const data=settings.data
  return <AdminSection title="Payments, files and customer policies">
    <ErrorText error={settings.error??error}/>
    {settings.isLoading&&<p role="status">Loading Studio settings…</p>}
    {data?.allowed_types&&<>
      <form className="studio-management-form" onSubmit={submit}>
        <label>Minimum order quantity<input name="minimum" type="number" min={1} max={100000} required defaultValue={data.minimum_order_quantity}/></label>
        <label>Maximum attachment size (MB)<input name="max" type="number" min={1} max={10} step={1} required defaultValue={data.max_bytes/1024/1024}/></label>
        <fieldset className="studio-builder-field"><legend>Allowed customer reference formats</legend>
          {fileTypes.map(([mime,label])=><label className="studio-manage-check" key={mime}>
            <input name="mime" type="checkbox" value={mime} defaultChecked={data.allowed_types.includes(mime)}/>{label}</label>)}
        </fieldset>
        <label>Cancellation cutoff<select name="cutoff" defaultValue={data.cancellation_limit}>
          <option value="before_confirmation">Before confirmation</option><option value="before_production">Before production</option>
          <option value="before_dispatch">Before dispatch</option></select></label>
        <label>Cancellation policy<textarea name="cancellation" defaultValue={data.cancellation_policy} maxLength={6000}/></label>
        <label>Refund policy<textarea name="refund" defaultValue={data.refund_policy} maxLength={6000}/></label>
        <label>Vendor balance settlement<select name="settlement" defaultValue={data.vendor_balance_gate}>
          <option value="completed">After order completion</option>
          <option value="completed_and_customer_paid">After order completion and full customer payment</option></select></label>
        <label className="studio-manage-check"><input type="checkbox" name="email" defaultChecked={data.email_notifications}/>
          Queue email notifications for the configured mail relay</label>
        <button type="submit" className="admin-button primary" disabled={busy}>Save policies</button>
      </form>
      <details><summary>Category advance and design requirements</summary>
      {data.categories?.map(category=><SettingsEntry key={category.id} busy={busy} label={category.label} save={fields=>{
        const input=readField(fields,'percent')
        return run(()=>save({category_id:category.id,advance_bps:input?paise(input):null,design_review_mode:readField(fields,'approval')}))
      }}><label>Advance override (%)<input name="percent" type="number" min={0} max={100} step=".01"
        placeholder="Use the Studio default" defaultValue={category.advance_bps==null?'':category.advance_bps/100}/></label>
        <label>Customer approval requirements<select name="approval" defaultValue={category.design_review_mode}>
          <option value="mockup">Approve a design with a mockup</option><option value="specification">Approve written production specifications</option>
        </select></label></SettingsEntry>)}</details>
      <details><summary>Notification templates</summary>
        <p>Use {'{reference}'} to insert the request or order reference.</p>
        {data.templates.filter(template=>!template.event.startsWith('supplier_') && template.event!=='production_released').map(template=><TemplateForm key={template.event} template={template} busy={busy} save={fields=>
          run(()=>save({template:{event:template.event,title:readField(fields,'title'),body:readField(fields,'body'),enabled:fields.has('enabled')}}))}/>)}
      </details>
      {message&&<p role="status">{message}</p>}
    </>}
  </AdminSection>
}

function SettingsEntry({label,busy,save,children}:{label:string;busy:boolean;save:(fields:FormData)=>Promise<unknown>;children:ReactNode}) {
  return <details><summary>{label}</summary><form className="studio-management-form" onSubmit={event=>{
    event.preventDefault();void save(new FormData(event.currentTarget))
  }}>{children}<button type="submit" className="admin-button" disabled={busy}>Save {label}</button></form></details>
}

function TemplateForm({template,busy,save}:{template:CommerceSettings['templates'][number];busy:boolean;save:(fields:FormData)=>Promise<unknown>}) {
  return <SettingsEntry label={template.event.replaceAll('_',' ')} busy={busy} save={save}>
    <label>Title<input name="title" maxLength={140} defaultValue={template.title} required/></label>
    <label>Message<textarea name="body" maxLength={1000} defaultValue={template.body} required/></label>
    <label className="studio-manage-check"><input name="enabled" type="checkbox" defaultChecked={template.enabled}/> Enable notification</label>
  </SettingsEntry>
}

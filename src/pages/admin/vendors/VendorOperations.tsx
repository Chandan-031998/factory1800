import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { Search } from 'lucide-react'
import { Link, useSearchParams } from 'react-router-dom'
import { vendorOperations, vendorQueryKey, type OperationalRow } from '../../../services/vendorAdmin'
import { vendorDate, vendorMoney } from './format'
import { operations, type OperationalColumn, type OperationalResource } from './operationalResources'
import { CatalogSettlement, CreateCatalogSettlement } from './CatalogSettlement'
import { VendorEmpty, VendorHeading, VendorLoading, VendorPager, VendorRefresh, VendorStatusBadge, VendorTable } from './shared'

function Field({ row, field }: { row: OperationalRow; field: OperationalColumn }) {
  const [key,,kind] = field
  const value = row[key]
  if (value === null || value === undefined || value === '') return '—'
  if (kind==='date' && typeof value==='string') return vendorDate(value)
  if (kind==='money' && typeof value==='number' && row.currency) return vendorMoney(value,row.currency)
  if (kind==='status' && typeof value==='string') return <VendorStatusBadge status={value} />
  if (typeof value==='boolean') return value?'Yes':'No'
  return typeof value==='string' ? value.replaceAll('_',' ') : value
}

export default function VendorOperations({ resource }: { resource: OperationalResource }) {
  const [params,setParams] = useSearchParams()
  const committedSearch = (params.get('q') ?? '').slice(0,120)
  const [search,setSearch] = useState(committedSearch)
  const vendor = params.get('vendor')
  const [settlement,setSettlement]=useState('')
  const parsedPage = Number(params.get('page') ?? '1')
  const page = Number.isInteger(parsedPage) && parsedPage >= 1 && parsedPage <= 100_000 ? parsedPage : 1
  const config = operations[resource]
  const detail = 'detail' in config ? config.detail : null
  const query = useQuery({ queryKey:[...vendorQueryKey,'operations',resource,vendor,committedSearch,page],
    queryFn:()=>vendorOperations.list(resource,vendor,committedSearch,page),retry:false })
  const update = (key: string,value: string) => {
    const next = new URLSearchParams(params)
    if (value) next.set(key,value)
    else next.delete(key)
    if (key!=='page') next.delete('page')
    setParams(next)
  }
  return <>
    <VendorHeading title={config.title}>{resource==='custom-requests'&&<Link className="admin-button" to="/admin/custom-studio/requests">Open Custom Studio</Link>}{resource==='quotations'&&<Link className="admin-button" to="/admin/vendors/quotations">Commercial quotations</Link>}{resource==='settlements'&&<Link className="admin-button" to="/admin/vendors/settlements">Payments &amp; Settlements</Link>}{resource==='vendor-invoices'&&<Link className="admin-button" to="/admin/vendors/vendor-invoices">Structured invoices</Link>}<VendorRefresh refresh={()=>void query.refetch()} fetching={query.isFetching} /></VendorHeading>
    <div className="admin-toolbar">
      <form className="admin-vendor-actions" onSubmit={event=>{event.preventDefault();update('q',search.trim())}}>
        <input aria-label={`Search ${config.title.toLowerCase()}`} placeholder="Search records" maxLength={120} value={search}
          onChange={event=>setSearch(event.target.value)} />
        <button type="submit" className="admin-button"><Search /> Search</button>
      </form>
      {vendor && <><Link className="admin-button" to={`/admin/vendors/${vendor}`}>Vendor profile</Link>
        <button className="admin-button" onClick={()=>update('vendor','')}>Show all vendors</button></>}
    </div>
    {resource==='settlements' && vendor && <CreateCatalogSettlement vendorId={vendor} saved={id=>{setSettlement(id);void query.refetch()}}/>}
    {settlement && <CatalogSettlement id={settlement} close={()=>setSettlement('')} refresh={()=>void query.refetch()}/>}
    {query.isLoading && <VendorLoading />}
    {query.isError && <p className="admin-error" role="alert">{query.error.message}</p>}
    {query.data && <>
      {query.data.rows.length ? <VendorTable columns={['Vendor',...config.columns.map(column=>column[1]),...((detail||resource==='settlements'||resource==='shipping')?['Actions']:[])]}>
        {query.data.rows.map(row=><tr key={row.id}>
          <td>{row.vendor_id
            ? <Link className="admin-vendor-table-link" to={`/admin/vendors/${row.vendor_id}`}>{row.store_name}</Link>
            : '—'}</td>
          {config.columns.map(field=><td key={field[0]}><Field field={field} row={row} /></td>)}
          {resource==='settlements'&&<td><button className="admin-button" onClick={()=>setSettlement(row.id)}>Statement</button></td>}
          {resource==='shipping'&&<td>{row.vendor_order_id ? <Link className="admin-button" to={`/admin/vendors/orders/${row.vendor_order_id}#shipment-${row.id}`}>Manage shipment</Link> : '—'}</td>}
          {detail&&<td><Link className="admin-button" to={`/admin/vendors/${detail}/${row.id}`}>View details</Link></td>}
        </tr>)}
      </VendorTable> : <VendorEmpty>No {config.title.toLowerCase()} records match this view.</VendorEmpty>}
      <VendorPager page={page} total={query.data.count} change={value=>update('page',String(value))} />
    </>}
  </>
}

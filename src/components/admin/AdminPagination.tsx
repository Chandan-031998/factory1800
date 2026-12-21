import { adminPageSize } from '../../lib/adminTable'

export function AdminPagination({page,count,change,size=adminPageSize}:{page:number;count:number;change:(page:number)=>void;size?:number}) {
  return <div className="admin-pagination">
    <span>{count} records</span>
    <div className="admin-actions">
      <button className="admin-button" disabled={page<=1} onClick={()=>change(page-1)}>Previous</button>
      <span>Page {page}</span>
      <button className="admin-button" disabled={page*size>=count} onClick={()=>change(page+1)}>Next</button>
    </div>
  </div>
}

begin;

-- Preserve the Phase 7 write/read check and align settlement links with the
-- actual INR catalogue statement scope.
create or replace function public.vendor_support_related(supplier uuid,kind text,target uuid)
returns boolean language plpgsql stable set search_path='' as $$
begin
  return case kind
    when 'product' then exists(select from public.vendor_products p where p.id=target and p.vendor_id=supplier)
    when 'assignment' then exists(select from public.catalog_vendor_assignments a where a.id=target and a.vendor_id=supplier)
    when 'order' then exists(select from public.vendor_orders o where o.id=target and o.vendor_id=supplier)
    when 'quotation' then exists(select from public.commercial_quotes q where q.id=target and q.vendor_id=supplier and q.latest_version is not null)
    when 'studio' then exists(select from public.customisation_vendor_assignments a
      join public.customisation_requests r on r.id=a.request_id
      where a.request_id=target and a.vendor_id=supplier and r.submitted_at is not null)
    when 'return' then exists(select from public.vendor_return_cases r where r.id=target and r.vendor_id=supplier)
    when 'invoice' then exists(select from public.supplier_invoices i where i.id=target and i.vendor_id=supplier and i.version>0)
    when 'settlement' then exists(select from public.vendor_settlements s where s.id=target and s.vendor_id=supplier and s.currency='INR'
      and exists(select from public.vendor_transactions t
        join public.vendor_orders w on w.id=t.vendor_order_id and w.vendor_id=supplier
        join public.orders o on o.id=w.catalog_order_id
        where t.catalog_settlement_id=s.id and t.vendor_id=supplier
          and t.transaction_type='earning' and t.source_reference='catalog:'||w.id))
    when 'category_request' then exists(select from public.vendor_category_requests r where r.id=target and r.vendor_id=supplier and r.state<>'draft')
    else false end;
end
$$;

create function public.vendor_support_record_candidates(side text,supplier uuid,kind text,search text default '',page_number integer default 1)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  perform public.vendor_support_authorize(side,supplier);
  if supplier is null or (side='vendor' and not public.vendor_operational_member(supplier)) then
    raise exception 'Related record unavailable' using errcode='42501';
  end if;
  if not coalesce((public.vendor_support_config(side,supplier)->'related_types') ? kind,false)
    or not coalesce(page_number between 1 and 100000,false) or length(coalesce(search,''))>120 then
    raise exception 'Invalid related record filters' using errcode='22023';
  end if;
  return (with candidates as (
    select p.id,p.name as label,p.sku as reference,p.created_at as recorded
    from public.vendor_products p where kind='product' and p.vendor_id=supplier
    union all
    select a.id,p.name||case when a.ended_at is not null then ' (ended)' else '' end,a.id::text,a.created_at
    from public.catalog_vendor_assignments a join public.products p on p.id=a.product_id
    where kind='assignment' and a.vendor_id=supplier
    union all
    select o.id,o.order_number,o.order_number,o.created_at from public.vendor_orders o where kind='order' and o.vendor_id=supplier
    union all
    select q.id,q.reference,q.reference,q.created_at from public.commercial_quotes q where kind='quotation' and q.vendor_id=supplier
    union all
    select r.id,r.product_name,r.reference,r.created_at from public.customisation_requests r
    where kind='studio' and exists(select from public.customisation_vendor_assignments a where a.request_id=r.id and a.vendor_id=supplier)
    union all
    select r.id,coalesce(i.product_name,'Return case'),r.id::text,r.created_at
    from public.vendor_return_cases r
    left join (public.vendor_order_items i join public.vendor_orders w on w.id=i.vendor_order_id)
      on i.id=r.vendor_order_item_id and w.vendor_id=r.vendor_id
    where kind='return' and r.vendor_id=supplier
    union all
    select i.id,i.reference,i.reference,i.created_at from public.supplier_invoices i where kind='invoice' and i.vendor_id=supplier
    union all
    select s.id,'Settlement',s.id::text,s.created_at from public.vendor_settlements s where kind='settlement' and s.vendor_id=supplier
    union all
    select r.id,c.name,r.reference,r.created_at from public.vendor_category_requests r
    join public.categories c on c.id=r.category_id where kind='category_request' and r.vendor_id=supplier
  ), matching as materialized (
    select c.* from candidates c where public.vendor_support_related(supplier,kind,c.id)
      and strpos(lower(concat_ws(' ',c.id,c.label,c.reference)),lower(btrim(coalesce(search,''))))>0
  ), page as (
    select * from matching order by recorded desc,id limit 25 offset (page_number-1)*25
  )
  select jsonb_build_object('count',(select count(*) from matching),'rows',coalesce((
    select jsonb_agg(jsonb_build_object('id',id,'label',label,'reference',reference) order by recorded desc,id)
    from page),'[]'::jsonb)));
end
$$;

create function public.vendor_return_record(target uuid,side text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb; supplier uuid;
begin
  if side='admin' then perform public.require_vendor_admin();
  elsif side is distinct from 'vendor' then raise exception 'Return case unavailable' using errcode='42501'; end if;
  select r.vendor_id into supplier from public.vendor_return_cases r where r.id=target;
  if supplier is null or (side='vendor' and not public.vendor_operational_member(supplier)) then
    raise exception 'Return case unavailable' using errcode='42501';
  end if;
  if side='admin' then perform public.require_vendor_admin(supplier); end if;

  select jsonb_build_object('id',r.id,'reference',r.id::text,'status',r.status,'created_at',r.created_at,
    'vendor_order_item_id',i.id,'vendor_order_id',w.id,'order_number',w.order_number,
    'product_name',i.product_name,'variant_description',i.variant_description,'quantity',i.quantity)||
    case when side='admin' then jsonb_build_object('vendor_id',r.vendor_id,
      'customer_return_id',(select cr.id from public.return_requests cr where cr.id=r.catalog_return_request_id
        and cr.order_id=w.catalog_order_id)) else '{}'::jsonb end
  into result from public.vendor_return_cases r
  left join (public.vendor_order_items i join public.vendor_orders w on w.id=i.vendor_order_id)
    on i.id=r.vendor_order_item_id and w.vendor_id=r.vendor_id
  where r.id=target;
  return result;
end
$$;

-- Exact Admin-only destinations for historical assignment and quote identities.
create function public.admin_vendor_archived_record(target uuid,kind text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb; supplier uuid;
begin
  perform public.require_vendor_admin();
  case kind
    when 'assignment' then
      select vendor_id into supplier from public.catalog_vendor_assignments where id=target;
      if supplier is not null then
        perform public.require_vendor_admin(supplier);
        result:=public.catalog_assignment_projection(target)||jsonb_build_object('vendor_id',supplier);
      end if;
    when 'legacy_quotation' then
      select q.vendor_id,jsonb_build_object('id',q.id,'vendor_id',q.vendor_id,'request_id',q.custom_request_id,
        'status',q.status,'proposed_customer_price',q.proposed_customer_price,'currency',q.currency,
        'estimated_delivery_days',q.estimated_delivery_days,'valid_until',q.valid_until,'created_at',q.created_at)
      into supplier,result from public.vendor_quotes q where q.id=target;
      if supplier is not null then perform public.require_vendor_admin(supplier); end if;
    else raise exception 'Invalid archive record kind' using errcode='22023';
  end case;
  if result is null then raise exception 'Record unavailable' using errcode='42501'; end if;
  return result;
end
$$;

create or replace function public.admin_vendor_order_detail(target uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare result jsonb;
begin
  perform public.require_vendor_admin();
  select jsonb_build_object(
    'order',jsonb_build_object('id',o.id,'vendor_id',v.id,'store_name',v.store_name,
      'order_number',o.order_number,'source_order_reference',o.source_order_reference,'payment_status',o.payment_status,
      'status',o.status,'currency',o.currency,'vendor_earnings',o.vendor_earnings,'created_at',o.created_at),
    'items',coalesce((select jsonb_agg((to_jsonb(i) - 'image_path')||jsonb_build_object('catalog_product_id',ci.product_id,
      'related_assignment_id',a.id,'related_submission_id',vp.id) order by i.id)
      from public.vendor_order_items i
      left join public.order_items ci on ci.id=i.catalog_order_item_id and ci.order_id=o.catalog_order_id
      left join public.catalog_vendor_assignments a on a.id=i.catalog_assignment_id and a.vendor_id=o.vendor_id
        and (ci.product_id is null or ci.product_id=a.product_id)
      left join public.vendor_products vp on vp.id=i.vendor_product_id and vp.vendor_id=o.vendor_id
      where i.vendor_order_id=o.id),'[]'),
    'history',coalesce((select jsonb_agg(to_jsonb(h) order by h.created_at desc)
      from public.vendor_order_status_history h where h.vendor_order_id=o.id),'[]'),
    'shipments',coalesce((select jsonb_agg(to_jsonb(s) - 'tracking_url' order by s.created_at desc)
      from public.vendor_shipments s where s.vendor_order_id=o.id),'[]'),
    'related',case when not public.is_vendor_member(o.vendor_id) and v.created_by_user_id is distinct from auth.uid() then
      jsonb_build_object(
        'returns',coalesce((select jsonb_agg(r.id order by r.created_at desc,r.id) from public.vendor_return_cases r
          join public.vendor_order_items i on i.id=r.vendor_order_item_id
          where r.vendor_id=o.vendor_id and i.vendor_order_id=o.id),'[]'),
        'invoices',coalesce((select jsonb_agg(jsonb_build_object('id',i.id,'reference',i.reference) order by i.id)
          from public.supplier_invoices i where i.vendor_id=o.vendor_id and public.supplier_invoice_can_access(i,'admin')
            and exists(select from public.supplier_invoice_lines l where l.invoice_id=i.id
              and l.version=case when i.version=0 then 1 else i.version end and l.order_id=o.id)),'[]'),
        'settlements',coalesce((select jsonb_agg(s.id order by s.id) from public.vendor_settlements s
          where o.catalog_order_id is not null and s.vendor_id=o.vendor_id and s.currency='INR'
            and exists(select from public.vendor_transactions t where t.catalog_settlement_id=s.id and t.vendor_id=o.vendor_id
              and t.vendor_order_id=o.id and t.transaction_type='earning' and t.source_reference='catalog:'||o.id)),'[]')
      ) end
  ) into strict result
  from public.vendor_orders o join public.vendors v on v.id=o.vendor_id where o.id=target;
  return result;
end
$$;

revoke all on function public.vendor_support_record_candidates(text,uuid,text,text,integer),
  public.vendor_return_record(uuid,text),public.admin_vendor_archived_record(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.vendor_support_record_candidates(text,uuid,text,text,integer),
  public.vendor_return_record(uuid,text),public.admin_vendor_archived_record(uuid,text) to authenticated;

commit;

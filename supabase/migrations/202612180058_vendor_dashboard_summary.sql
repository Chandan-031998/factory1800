begin;

create or replace function public.admin_vendor_dataset_list(
  q text default '', supplier uuid default null, category uuid default null,
  review_status text default null, stock text default null, images text default null, page_number integer default 1
)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare result jsonb;
begin
  perform public.require_vendor_admin();
  if length(coalesce(q,''))>120 or not coalesce(page_number between 1 and 100000,false)
    or (stock is not null and stock not in ('available','out','low'))
    or (images is not null and images not in ('available','missing')) then
    raise exception 'Invalid dataset filters' using errcode='22023';
  end if;
  with candidates as materialized (
    select p.id,p.vendor_id,v.store_name,p.name,p.sku,p.vendor_price,p.available_quantity,p.low_stock_threshold,
      p.approval_status,p.submitted_at,p.updated_at,coalesce(parent.name,c.name) as category_name,
      coalesce(p.approval_status='draft' and last_event.event='corrections',false) as corrections_requested,
      case when parent.id is not null then c.name end as subcategory_name,p.primary_image_path
    from public.vendor_products p
    join public.vendors v on v.id=p.vendor_id
    left join public.categories c on c.id=p.category_id
    left join public.categories parent on parent.id=c.parent_id
    left join lateral (
      select e.event from public.vendor_dataset_events e where e.product_id=p.id order by e.id desc limit 1
    ) last_event on true
    where (supplier is null or p.vendor_id=supplier)
      and (category is null or category in (c.id,c.parent_id))
      and (review_status is null or p.approval_status=review_status
        or (review_status='pending_review' and p.approval_status in ('submitted','under_review'))
        or (review_status='corrections_requested' and p.approval_status='draft' and last_event.event='corrections'))
      and (stock is null or case stock when 'available' then p.available_quantity>0
        when 'out' then p.available_quantity=0 else p.available_quantity>0 and p.available_quantity<=p.low_stock_threshold end)
      and strpos(lower(concat_ws(' ',p.name,p.sku,v.store_name, c.name,parent.name)),lower(coalesce(btrim(q),'')))>0
  ), filtered as materialized (
    select * from candidates p
    where images is null
      or (images='available') = exists (
        select from public.vendor_reviewable_media(p.id) where mimetype like 'image/%'
      )
  ), page as (
    select * from filtered order by updated_at desc nulls last,id offset (page_number-1)*25 limit 25
  )
  select jsonb_build_object(
    'count',(select count(*) from filtered),
    'rows',coalesce((select jsonb_agg(to_jsonb(p)-'primary_image_path'||jsonb_build_object(
      'media',public.vendor_dataset_image_summary(p.id,p.primary_image_path),
      'variants',(select jsonb_build_object('total',count(*),'in_stock',count(*) filter(where is_active and available_quantity>0),
        'available_units',coalesce(sum(available_quantity) filter(where is_active),0))
        from public.vendor_product_variants where product_id=p.id))
      order by p.updated_at desc nulls last,p.id) from page p),'[]'::jsonb),
    'vendors',coalesce((select jsonb_agg(jsonb_build_object('id',v.id,'name',v.store_name) order by v.store_name,v.id)
      from public.vendors v where exists(select from public.vendor_products p where p.vendor_id=v.id)),'[]'::jsonb),
    'categories',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',concat_ws(' / ',parent.name,c.name))
      order by coalesce(parent.name,c.name),parent.id nulls first,c.name,c.id)
      from public.categories c left join public.categories parent on parent.id=c.parent_id
      where exists(select from public.vendor_products p join public.categories assigned on assigned.id=p.category_id
        where c.id in (assigned.id,assigned.parent_id))),'[]'::jsonb)
  ) into result;
  return result;
end
$$;

-- Helpers are private. The two public entry points enforce their own scope before
-- calling them. All period bounds are half-open Kolkata calendar dates.
create function public.vendor_dashboard_bounds(start_day date,end_day date)
returns table (since timestamptz, until timestamptz)
language plpgsql immutable set search_path=''
as $$
begin
  if start_day is null or end_day is null or not isfinite(start_day) or not isfinite(end_day)
    or end_day<start_day or end_day-start_day>365 then
    raise exception 'Select a date range of up to 366 days' using errcode='22023';
  end if;
  return query select start_day::timestamp at time zone 'Asia/Kolkata', (end_day+1)::timestamp at time zone 'Asia/Kolkata';
end
$$;

create function public.vendor_dashboard_operations(scope uuid)
returns jsonb language sql stable set search_path=''
as $$
  select jsonb_build_object(
    'datasets',(select jsonb_build_object('submitted',count(*) filter(where p.approval_status='submitted'),
      'under_review',count(*) filter(where p.approval_status='under_review'))
      from public.vendor_products p where (scope is null or p.vendor_id=scope)),
    'assignments',(select jsonb_build_object('active',count(*),'pending_confirmation',count(*) filter(where a.confirmed_at is null),
      'price_proposals',count(*) filter(where a.proposed_price_paise is not null),
      'unavailable_variants',(select count(*) from public.catalog_vendor_assignments ca
        join public.product_variants pv on pv.product_id=ca.product_id and pv.is_active
        left join public.inventory inv on inv.variant_id=pv.id
        where ca.ended_at is null and ca.confirmed_at is not null and (scope is null or ca.vendor_id=scope)
          and coalesce(inv.quantity_on_hand-inv.quantity_reserved,0)<=0))
      from public.catalog_vendor_assignments a where a.ended_at is null and (scope is null or a.vendor_id=scope)),
    'fulfilments',(select jsonb_build_object('new',count(*) filter(where w.status='new'),
      'preparing',count(*) filter(where w.status in ('accepted','processing','packed')),
      'ready_for_pickup',count(*) filter(where w.status='ready_to_ship'))
      from public.vendor_orders w where w.catalog_order_id is not null and (scope is null or w.vendor_id=scope)),
    'shipping',(select jsonb_build_object(
      'scheduled',count(*) filter(where s.pickup_scheduled_at is not null and s.picked_up_at is null and w.status='ready_to_ship'),
      'collected_for_inspection',count(*) filter(where s.picked_up_at is not null and s.inspection_result is null and w.status='ready_to_ship'),
      'in_transit',count(*) filter(where s.status in ('dispatched','in_transit')))
      from public.vendor_shipments s join public.vendor_orders w on w.id=s.vendor_order_id
      where w.catalog_order_id is not null and s.fulfilment_type='factory1800' and (scope is null or w.vendor_id=scope)),
    'open_returns',(select count(*) from public.vendor_return_cases r
      where r.status in ('requested','vendor_review','approved','picked_up','received','inspected','refund_pending')
        and (scope is null or r.vendor_id=scope)),
    'released_studio_work',(select count(*) from public.customisation_production_orders p
      left join public.customisation_vendor_assignments a on a.id=p.vendor_assignment_id
      where p.released_at is not null and p.status in ('confirmed','in_production')
        and (scope is null or (a.vendor_id=scope and a.status='selected')))
  )
$$;

create function public.vendor_dashboard_flow(scope uuid, since timestamptz, until timestamptz)
returns jsonb language sql stable set search_path=''
as $$
  select jsonb_build_object(
    'fulfilments_created',(select count(*) from public.vendor_orders w
      where w.catalog_order_id is not null and (scope is null or w.vendor_id=scope) and w.created_at>=since and w.created_at<until),
    'deliveries_completed',(select count(*) from public.vendor_orders w
      where w.catalog_order_id is not null and (scope is null or w.vendor_id=scope) and w.delivered_at>=since and w.delivered_at<until),
    'returns_opened',(select count(*) from public.vendor_return_cases r
      where (scope is null or r.vendor_id=scope) and r.created_at>=since and r.created_at<until)
  )
$$;

create function public.admin_vendor_dashboard_activity(since timestamptz,until timestamptz)
returns jsonb language sql stable set search_path=''
as $$
  with events as (
    select 'dataset' as kind,e.id::text as id,e.event as action,e.product_id as target,e.occurred_at as happened from public.vendor_dataset_events e
    where e.occurred_at>=since and e.occurred_at<until
    union all
    select 'quotation',e.id::text,e.action,e.quote_id,e.created_at
    from public.commercial_quote_events e join public.commercial_quotes q on q.id=e.quote_id
    where e.created_at>=since and e.created_at<until and e.action not in ('save','draft')
      and not public.is_vendor_member(q.vendor_id)
      and not exists(select from public.vendors v where v.id=q.vendor_id and v.created_by_user_id=auth.uid())
    union all
    select 'category',e.id::text,e.action,e.request_id,e.created_at
    from public.vendor_category_request_events e join public.vendor_category_requests q on q.id=e.request_id
    where e.created_at>=since and e.created_at<until and e.state<>'draft'
      and not public.is_vendor_member(q.vendor_id)
      and not exists(select from public.vendors v where v.id=q.vendor_id and v.created_by_user_id=auth.uid())
    union all
    select 'invoice',e.id::text,e.action,e.invoice_id,e.occurred_at
    from public.supplier_invoice_events e join public.supplier_invoices i on i.id=e.invoice_id
    where e.occurred_at>=since and e.occurred_at<until and e.state<>'draft' and public.supplier_invoice_can_access(i,'admin')
    union all
    select 'assignment',l.id::text,l.action,a.product_id,l.created_at
    from public.audit_logs l join public.catalog_vendor_assignments a on l.record_id=a.id::text
    where l.created_at>=since and l.created_at<until and l.table_name='catalog_vendor_assignments'
      and l.action in ('catalog.vendor_assignment','catalog.vendor_assignment_ended','catalog.vendor_proposed_price_review')
    union all
    -- These two assignment actions emit Admin notices. Project the joined product ID only.
    select 'assignment_notice',n.id::text,n.type,p.id,n.created_at
    from public.notifications n join public.products p on n.data->>'url'='/admin/products/'||p.id::text||'/edit'
    where n.user_id=auth.uid() and n.created_at>=since and n.created_at<until
      and n.type in ('catalog.vendor_confirmed','catalog.vendor_price_proposed')
    union all
    select 'order',l.id::text,l.action,w.id,l.created_at
    from public.audit_logs l join public.vendor_orders w on l.record_id=w.id::text
    where l.created_at>=since and l.created_at<until and l.table_name='vendor_orders'
      and l.action in ('catalog.stock_unavailable','catalog.preparation_delay')
    union all
    select 'order',l.id::text,l.action,i.vendor_order_id,l.created_at
    from public.audit_logs l join public.vendor_order_items i
      on (l.table_name='vendor_order_items' and l.record_id=i.id::text)
        or (l.table_name='order_items' and l.record_id=i.catalog_order_item_id::text)
    where l.created_at>=since and l.created_at<until and l.action in ('catalog.order_line_cancelled','catalog.order_line_reassigned')
    union all
    select 'settlement',l.id::text,l.action,s.id,l.created_at
    from public.audit_logs l join public.vendor_settlements s on l.record_id=s.id::text
    where l.created_at>=since and l.created_at<until and l.table_name='vendor_settlements'
      and l.action in ('catalog.settlement_paid_v6','catalog.settlement_question','catalog.settlement_resolved','catalog.settlement_adjusted')
      and not public.is_vendor_member(s.vendor_id)
      and not exists(select from public.vendors v where v.id=s.vendor_id and v.created_by_user_id=auth.uid())
    union all
    select 'support',l.id::text,l.action,t.id,l.created_at
    from public.audit_logs l join public.vendor_support_tickets t on l.record_id=t.id::text
    where l.created_at>=since and l.created_at<until and l.table_name='vendor_support_tickets'
      and l.action in ('vendor.support_create','vendor.support_reply','vendor.support_status','vendor.support_reopen','vendor.support_priority','vendor.support_assign')
      and not public.is_vendor_member(t.vendor_id)
      and not exists(select from public.vendors v where v.id=t.vendor_id and v.created_by_user_id=auth.uid())

    union all
    select 'account',l.id::text,l.action,v.id,l.created_at
    from public.audit_logs l join public.vendors v on l.record_id=v.id::text
    where l.created_at>=since and l.created_at<until and l.table_name='vendors'
      and l.action in ('vendor.start','vendor.corrections','vendor.approve','vendor.reject','vendor.suspend','vendor.reactivate','vendor.onboarding_submitted')
  ), recent as (
    select * from events order by happened desc,kind,id desc,target limit 20
  )
  select coalesce(jsonb_agg(jsonb_build_object('kind',kind,'key',id::text,'action',action,
    'target',target,'occurred_at',happened) order by happened desc,kind,id desc,target),'[]'::jsonb) from recent
$$;

create function public.admin_vendor_dashboard(start_day date,end_day date)
returns jsonb language plpgsql stable security definer set search_path=''
as $$
declare
  since timestamptz;
  until timestamptz;
  settlements jsonb;
  quotes jsonb;
  invoices jsonb;
begin
  perform public.require_vendor_admin();
  select b.since,b.until into since,until from public.vendor_dashboard_bounds(start_day,end_day) b;
  settlements:=public.catalog_settlement_list('admin')->'summary';
  quotes:=public.commercial_quote_list('admin')->'counts';
  invoices:=public.supplier_invoice_list('admin')->'summary';

  return (with scoped_settlements as materialized (
    -- The same unfiltered catalogue/INR scope as catalog_settlement_list.
    select s.* from public.vendor_settlements s join public.vendors v on v.id=s.vendor_id
    where s.currency='INR' and not public.is_vendor_member(s.vendor_id) and v.created_by_user_id is distinct from auth.uid()
      and exists(select from public.vendor_transactions t join public.vendor_orders w on w.id=t.vendor_order_id
        join public.orders o on o.id=w.catalog_order_id where t.catalog_settlement_id=s.id and t.vendor_id=s.vendor_id
          and t.transaction_type='earning' and t.source_reference='catalog:'||w.id)
  )
  select jsonb_build_object('as_of',statement_timestamp(),'start_day',start_day,'end_day',end_day,
    'current',public.vendor_dashboard_operations(null)||jsonb_build_object(
      'vendor_statuses',coalesce((select jsonb_object_agg(v.status,v.total) from (
        select status,count(*) total from public.vendors group by status
      ) v),'{}'::jsonb),
      'approval_queue',(select jsonb_build_object(
        'pending_verification',count(*) filter(where v.status='pending_verification'),
        'under_review',count(*) filter(where v.status='under_review'))
        from public.vendors v where v.onboarding_completed),
      'category_review',((public.vendor_category_request_list('admin')->'counts')->>'pending')::bigint,
      'quote_admin_response',(quotes->>'awaiting_admin_response')::bigint,
      'quote_vendor_response',(quotes->>'awaiting_vendor_response')::bigint,
      'invoice_review',(invoices->>'awaiting')::bigint,
      'support_open',((public.vendor_support_list('admin')->'summary')->>'open')::bigint,
      'settlement_pending',(select count(*) from scoped_settlements where status='pending'),
      'settlement_disputed',(select count(*) from scoped_settlements where status='disputed')
    ),
    'period',public.vendor_dashboard_flow(null,since,until)||jsonb_build_object(
      'registrations',(select count(*) from public.vendors v where v.created_at>=since and v.created_at<until),
      'retail_receipts_paise',(select coalesce(sum(p.amount_paise),0)::text from public.payments p
        where p.currency='INR' and p.status in ('paid','partially_refunded','refunded')
          and p.created_at>=since and p.created_at<until),
      'supplier_line_value_paise',(select case when count(*)=count(i.supply_price_paise)
        then coalesce(sum(i.supply_price_paise::bigint*i.quantity),0)::text end
        from public.vendor_orders w join public.vendor_order_items i on i.vendor_order_id=w.id
        where w.catalog_order_id is not null and w.currency='INR' and w.created_at>=since and w.created_at<until
          and w.status not in ('cancelled','rejected','returned') and i.status not in ('cancelled','rejected','returned')),
      'recorded_earnings_paise',(select coalesce(sum(t.amount*100),0)::numeric(30,0)::text
        from public.vendor_transactions t join scoped_settlements s on s.id=t.catalog_settlement_id and s.vendor_id=t.vendor_id
        join public.vendor_orders w on w.id=t.vendor_order_id and w.vendor_id=t.vendor_id
        where t.currency='INR' and t.transaction_type='earning' and t.source_reference='catalog:'||w.id
          and w.catalog_order_id is not null and t.occurred_at>=since and t.occurred_at<until),
      'authorized_adjustments_paise',(select coalesce(sum(t.amount*100),0)::numeric(30,0)::text
        from public.vendor_transactions t join scoped_settlements s on s.id=t.catalog_settlement_id and s.vendor_id=t.vendor_id
        where t.currency='INR' and t.transaction_type in ('return_adjustment','refund_adjustment','tax')
          and t.source_reference like 'catalog:adjustment:%' and t.occurred_at>=since and t.occurred_at<until),
      'approved_invoice_claims_paise',(select coalesce(sum(v.total_paise),0)::text
        from public.supplier_invoices i join public.supplier_invoice_versions v on v.invoice_id=i.id and v.number=i.approved_version
        where i.state='approved' and public.supplier_invoice_can_access(i,'admin') and v.invoice_date between start_day and end_day),
      'payment_confirmations',(select count(confirmed_payment_paise) from scoped_settlements
        where status='completed' and bank_confirmed_at>=since and bank_confirmed_at<until),
      'payments_recorded_paise',(select case
        when count(confirmed_payment_paise)=0 and count(*)>0 then null else coalesce(sum(confirmed_payment_paise),0)::text end
        from scoped_settlements where status='completed' and bank_confirmed_at>=since and bank_confirmed_at<until)
    ),
    'settlements',settlements||jsonb_build_object('payable_paise',(select coalesce(sum(payable_amount*100),0)::numeric(30,0)::text
      from scoped_settlements)),
    'registrations_by_day',coalesce((select jsonb_agg(to_jsonb(d) order by d.day) from (
      select (v.created_at at time zone 'Asia/Kolkata')::date as day,count(*) total from public.vendors v
      where v.created_at>=since and v.created_at<until group by 1
    ) d),'[]'::jsonb),
    'activity',public.admin_vendor_dashboard_activity(since,until)
  ));
end
$$;

create function public.vendor_dashboard_summary(target uuid,start_day date,end_day date)
returns jsonb language plpgsql stable security definer set search_path=''
as $$
declare
  since timestamptz;
  until timestamptz;
  quotes jsonb;
begin
  if not public.vendor_operational_member(target) then
    raise exception 'Vendor dashboard unavailable' using errcode='42501';
  end if;
  select b.since,b.until into since,until from public.vendor_dashboard_bounds(start_day,end_day) b;
  quotes:=public.commercial_quote_list('vendor',target)->'counts';
  return jsonb_build_object('vendor_id',target,'as_of',statement_timestamp(),'start_day',start_day,'end_day',end_day,
    'current',(public.vendor_dashboard_operations(target)#-'{assignments,price_proposals}')||jsonb_build_object(
      'quotes_awaiting_vendor',(quotes->>'awaiting_vendor_response')::bigint),
    'period',public.vendor_dashboard_flow(target,since,until),
    'settlements',public.catalog_settlement_list('vendor',target)->'summary');
end
$$;

revoke all on function public.vendor_dashboard_bounds(date,date),public.vendor_dashboard_operations(uuid),
  public.vendor_dashboard_flow(uuid,timestamptz,timestamptz),public.admin_vendor_dashboard_activity(timestamptz,timestamptz),
  public.admin_vendor_dashboard(date,date),public.vendor_dashboard_summary(uuid,date,date)
  from public,anon,authenticated,service_role;
grant execute on function public.admin_vendor_dashboard(date,date),public.vendor_dashboard_summary(uuid,date,date) to authenticated;

commit;

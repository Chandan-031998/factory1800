begin;

alter table public.vendor_transactions add column catalog_settlement_id uuid references public.vendor_settlements(id) on delete restrict;
create index vendor_transactions_catalog_settlement on public.vendor_transactions(catalog_settlement_id)
  where catalog_settlement_id is not null;
alter table public.vendor_settlements add column payment_reference text, add column bank_confirmed_at timestamptz;
create unique index vendor_settlement_payment_reference on public.vendor_settlements(lower(payment_reference)) where payment_reference is not null;

create function public.admin_record_catalog_cod_collection(target uuid, receipt text)
returns void language plpgsql security definer set search_path = '' as $$
declare parent public.orders%rowtype;
begin
  perform public.require_vendor_admin();
  if length(coalesce(btrim(receipt),'')) not between 4 and 180 then raise exception 'Enter the confirmed collection reference'; end if;
  select * into strict parent from public.orders where id=target for update;
  if parent.payment_method<>'cod' or parent.status not in ('delivered','return_requested','returned') then raise exception 'Confirm delivery before recording COD collection'; end if;
  if parent.payment_status='paid' and exists (
    select from public.payments where order_id=target and provider='cod' and provider_payment_id=lower(btrim(receipt)) and status='paid'
  ) then return; end if;
  if parent.payment_status<>'pending' then raise exception 'Payment is already recorded or unavailable'; end if;
  insert into public.payments(order_id,provider,provider_payment_id,idempotency_key,amount_paise,status)
    values(target,'cod',lower(btrim(receipt)),'catalog:cod:'||target,parent.total_paise,'paid');
  update public.orders set payment_status='paid' where id=target;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'catalog.cod_collection','orders',target::text,jsonb_build_object('receipt',btrim(receipt),'amount_paise',parent.total_paise));
end
$$;

create function public.admin_build_catalog_vendor_settlement(supplier uuid, period_start date, period_end date)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  batch uuid;
  record_count integer;
  gross numeric;
  max_days integer := least(90,greatest(1,public.commerce_setting_int('vendor_settlement_cycle_days',7)));
  return_days integer := greatest(0,public.commerce_setting_int('return_window_days',0));
begin
  perform public.require_vendor_admin(supplier);
  if supplier is null or period_start is null or period_end is null or period_end<period_start or
    period_end-period_start>=max_days or period_end>=timezone('Asia/Kolkata',now())::date then
    raise exception 'Select a completed settlement period within the configured cycle length';
  end if;
  perform from public.vendors where id=supplier for update;
  select s.id into batch from public.vendor_settlements s
    where vendor_id=supplier and cycle_start=period_start and cycle_end=period_end;
  if batch is not null then
    if exists(select from public.vendor_transactions where catalog_settlement_id=batch) then return batch; end if;
    raise exception 'A settlement already exists for this vendor and period';
  end if;
  insert into public.vendor_settlements(vendor_id,cycle_start,cycle_end)
    values(supplier,period_start,period_end) returning id into batch;
  insert into public.vendor_transactions(vendor_id,vendor_order_id,transaction_type,amount,source_reference,occurred_at,catalog_settlement_id)
    select supplier,w.id,'earning',sum(i.supply_price_paise::bigint*i.quantity)/100.0,
      'catalog:'||w.id,w.delivered_at,batch
    from public.vendor_orders w join public.orders p on p.id=w.catalog_order_id
      join public.vendor_order_items i on i.vendor_order_id=w.id
    where w.vendor_id=supplier and w.status='delivered' and w.delivered_at is not null
      and timezone('Asia/Kolkata',w.delivered_at)::date between period_start and period_end
      and w.delivered_at+make_interval(days=>return_days)<=now()
      and p.payment_status='paid' and p.status='delivered' and i.status='delivered'
      and not exists(select from public.return_requests r where r.order_id=p.id and r.status not in ('rejected','cancelled'))
      and not exists(select from public.vendor_return_cases r join public.vendor_order_items ri on ri.id=r.vendor_order_item_id
        where ri.vendor_order_id=w.id and r.status<>'rejected')
    group by w.id
    on conflict(vendor_id,transaction_type,source_reference) do nothing;
  get diagnostics record_count=row_count;
  if record_count=0 then raise exception 'No eligible, unsettled deliveries in this period'; end if;
  select sum(amount) into gross from public.vendor_transactions where catalog_settlement_id=batch;
  update public.vendor_settlements set gross_amount=gross,payable_amount=gross where id=batch;
  insert into public.vendor_notifications(vendor_id,title,body,destination)
    values(supplier,'Settlement eligible','A settlement statement for fulfilled orders is ready.','/settlements');
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'catalog.settlement_created','vendor_settlements',batch::text,jsonb_build_object('payable',gross,'orders',record_count));
  return batch;
end
$$;

create function public.admin_catalog_vendor_settlement_state(target uuid, next_status text, reference text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare s public.vendor_settlements%rowtype;
begin
  perform public.require_vendor_admin();
  select * into strict s from public.vendor_settlements where id=target for update;
  perform public.require_vendor_admin(s.vendor_id);
  if not exists (select from public.vendor_transactions where catalog_settlement_id=target) then raise exception 'Settlement unavailable'; end if;
  if s.status=next_status then return; end if;
  if not coalesce(case s.status
    when 'pending' then next_status in ('processing','disputed')
    when 'processing' then next_status in ('completed','failed','disputed')
    when 'disputed' then next_status='pending'
    when 'failed' then next_status='pending'
    else false end,false) then raise exception 'Invalid settlement transition'; end if;
  if next_status='completed' and length(coalesce(btrim(reference),'')) not between 4 and 180 then
    raise exception 'Enter the actual confirmed bank payment reference';
  end if;
  if next_status='completed' then
    perform p.id from public.vendor_transactions t join public.vendor_orders w on w.id=t.vendor_order_id
      join public.orders p on p.id=w.catalog_order_id where t.catalog_settlement_id=target order by p.id for update of p;
  end if;
  if next_status='completed' and exists (
    select from public.vendor_transactions t join public.vendor_orders w on w.id=t.vendor_order_id
    join public.orders p on p.id=w.catalog_order_id
    where t.catalog_settlement_id=target and (w.status<>'delivered' or p.status<>'delivered' or p.payment_status<>'paid'
      or exists (select from public.return_requests r where r.order_id=p.id and r.status not in ('rejected','cancelled'))
      or exists (select from public.vendor_return_cases vrc join public.vendor_order_items i on i.id=vrc.vendor_order_item_id
        where i.vendor_order_id=w.id and vrc.status<>'rejected'))
  ) then raise exception 'A delivery or return changed after settlement creation'; end if;
  update public.vendor_settlements set status=next_status,
    payment_reference=case when next_status='completed' then btrim(reference) else null end,
    bank_confirmed_at=case when next_status='completed' then now() else null end,
    processed_at=case when next_status='completed' then now() else processed_at end
    where id=target;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'catalog.settlement_status','vendor_settlements',target::text,jsonb_build_object('status',next_status,'reference',reference));
  if next_status='completed' then
    insert into public.vendor_notifications(vendor_id,title,body,destination)
      values(s.vendor_id,'Settlement paid','The bank payment was recorded for your settlement.','/settlements');
  end if;
end
$$;

create function public.admin_catalog_settlement_statement(target uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_vendor_admin();
  return (
    select jsonb_build_object('id',s.id,'status',s.status,'gross',s.gross_amount,'payable',s.payable_amount,
      'payment_reference',s.payment_reference,'bank_confirmed_at',s.bank_confirmed_at,'orders',
      jsonb_agg(jsonb_build_object('reference',w.order_number,'amount',t.amount,'delivered_at',w.delivered_at) order by w.delivered_at,w.id))
    from public.vendor_settlements s join public.vendor_transactions t on t.catalog_settlement_id=s.id
      join public.vendor_orders w on w.id=t.vendor_order_id
    where s.id=target group by s.id
  );
end
$$;

create function public.admin_catalog_operations_summary()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_vendor_admin();
  return jsonb_build_object(
    'vendors',(select count(*) from public.vendors),
    'approved_vendors',(select count(*) from public.vendors where status='approved'),
    'approval_queue',(select count(*) from public.vendors where status in ('pending_verification','under_review')),
    'assigned',(select count(*) from public.catalog_vendor_assignments a join public.products p on p.id=a.product_id where a.ended_at is null and p.status<>'archived'),
    'unassigned',(select count(*) from public.products p where status<>'archived' and not exists
      (select from public.catalog_vendor_assignments a where a.product_id=p.id and a.ended_at is null)),
    'available',(select count(distinct p.id) from public.products p join public.product_variants v on v.product_id=p.id
      join public.inventory i on i.variant_id=v.id where p.status='published' and public.catalog_product_routable(p.id) and v.is_active and i.quantity_on_hand>i.quantity_reserved),
    'out_of_stock',(select count(*) from public.products p where p.status='published' and (not public.catalog_product_routable(p.id) or not exists
      (select from public.product_variants v join public.inventory i on i.variant_id=v.id
       where v.product_id=p.id and v.is_active and i.quantity_on_hand>i.quantity_reserved))),
    'orders_today',(select count(*) from public.orders where timezone('Asia/Kolkata',placed_at)::date=timezone('Asia/Kolkata',now())::date),
    'awaiting_acceptance',(select count(*) from public.vendor_orders where catalog_order_id is not null and status='new'),
    'preparing',(select count(*) from public.vendor_orders where catalog_order_id is not null and status in ('accepted','processing')),
    'ready_for_pickup',(select count(*) from public.vendor_orders w where w.catalog_order_id is not null and w.status='ready_to_ship'
      and not exists(select from public.vendor_shipments s where s.vendor_order_id=w.id and s.picked_up_at is not null)),
    'in_transit',(select count(*) from public.vendor_orders where catalog_order_id is not null and status='shipped'),
    'delivered',(select count(*) from public.vendor_orders where catalog_order_id is not null and status='delivered'),
    'pending_settlements',(select count(*) from public.vendor_settlements where status in ('pending','processing','disputed')),
    'vendor_supply_paise',(select coalesce(sum(i.supply_price_paise::bigint*i.quantity),0) from public.vendor_order_items i
      join public.vendor_orders w on w.id=i.vendor_order_id where w.catalog_order_id is not null and w.status='delivered')
  );
end
$$;

revoke all on function public.admin_record_catalog_cod_collection(uuid,text),public.admin_build_catalog_vendor_settlement(uuid,date,date),
  public.admin_catalog_vendor_settlement_state(uuid,text,text),public.admin_catalog_settlement_statement(uuid),
  public.admin_catalog_operations_summary() from public,anon,authenticated;
grant execute on function public.admin_record_catalog_cod_collection(uuid,text),public.admin_build_catalog_vendor_settlement(uuid,date,date),
  public.admin_catalog_vendor_settlement_state(uuid,text,text),public.admin_catalog_settlement_statement(uuid),
  public.admin_catalog_operations_summary() to authenticated;

commit;

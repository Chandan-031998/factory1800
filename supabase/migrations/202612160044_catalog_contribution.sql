begin;

create table public.catalog_order_expenses (
  order_id uuid not null references public.orders(id) on delete restrict,
  basis text not null check (basis in ('estimated','actual')),
  shipping_paise integer not null check (shipping_paise>=0),
  marketing_paise integer not null check (marketing_paise>=0),
  packaging_paise integer not null check (packaging_paise>=0),
  processing_paise integer not null check (processing_paise>=0),
  internal_supply_paise integer not null check (internal_supply_paise>=0),
  other_paise integer not null check (other_paise>=0),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id) on delete set null,
  primary key(order_id,basis)
);
alter table public.catalog_order_expenses enable row level security;
revoke all on public.catalog_order_expenses from public,anon,authenticated;
grant select on public.catalog_order_expenses to authenticated;
create policy catalog_order_expense_finance_read on public.catalog_order_expenses for select to authenticated
  using ((select public.vendor_admin_authorized()));

create function public.admin_save_catalog_order_expenses(target uuid,cost_basis text,amounts jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare old_values jsonb;
begin
  perform public.require_vendor_admin();
  perform from public.orders where id=target for update;
  if not found then raise exception 'Order unavailable'; end if;
  select to_jsonb(e) into old_values from public.catalog_order_expenses e where e.order_id=target and e.basis=cost_basis;
  insert into public.catalog_order_expenses(order_id,basis,shipping_paise,marketing_paise,packaging_paise,processing_paise,
    internal_supply_paise,other_paise,updated_by)
    values(target,cost_basis,(amounts->>'shipping')::integer,(amounts->>'marketing')::integer,(amounts->>'packaging')::integer,
      (amounts->>'processing')::integer,(amounts->>'internal_supply')::integer,(amounts->>'other')::integer,auth.uid())
  on conflict(order_id,basis) do update set shipping_paise=excluded.shipping_paise,marketing_paise=excluded.marketing_paise,
    packaging_paise=excluded.packaging_paise,processing_paise=excluded.processing_paise,internal_supply_paise=excluded.internal_supply_paise,
    other_paise=excluded.other_paise,updated_at=now(),updated_by=excluded.updated_by;
  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
    values(auth.uid(),'catalog.expenses_recorded','catalog_order_expenses',target::text,old_values,jsonb_build_object('basis',cost_basis,'paise',amounts));
end
$$;

create function public.admin_catalog_contribution(period_start date,period_end date,cost_basis text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_vendor_admin();
  if period_start is null or period_end is null or period_end<period_start or period_end-period_start>366
    or not coalesce(cost_basis in ('estimated','actual'),false) then raise exception 'Select a valid reporting period and expense basis'; end if;
  return (
    with orders_in_period as (
      select id,subtotal_paise,shipping_paise,discount_paise
      from public.orders o
      where o.placed_at>=period_start::timestamp at time zone 'Asia/Kolkata'
        and o.placed_at<(period_end+1)::timestamp at time zone 'Asia/Kolkata'
        and o.payment_status in ('paid','partially_refunded','refunded') and o.status<>'cancelled'
    ), totals as (
      select count(*) orders,count(e.order_id) costed_orders,
        coalesce(sum(o.subtotal_paise::bigint+o.shipping_paise),0) sales,
        coalesce(sum(o.discount_paise),0) discounts,
        coalesce(sum(v.supply),0) vendor_supply,coalesce(sum(r.amount),0) refund_losses,
        coalesce(sum(e.shipping_paise),0) shipping,coalesce(sum(e.marketing_paise),0) marketing,
        coalesce(sum(e.packaging_paise),0) packaging,coalesce(sum(e.processing_paise),0) processing,
        coalesce(sum(e.internal_supply_paise),0) internal_supply,coalesce(sum(e.other_paise),0) other
      from orders_in_period o left join public.catalog_order_expenses e on e.order_id=o.id and e.basis=cost_basis
      left join lateral (select sum(i.quantity::bigint*i.supply_price_paise) supply from public.vendor_orders w join public.vendor_order_items i
        on i.vendor_order_id=w.id where w.catalog_order_id=o.id and i.status<>'cancelled') v on true
      left join lateral (select sum(f.amount_paise) amount from public.refunds f where f.order_id=o.id and f.status in ('paid','refunded')) r on true
    )
    select to_jsonb(t)||jsonb_build_object('contribution',case when orders=costed_orders then
      sales-discounts-vendor_supply-refund_losses-shipping-marketing-packaging-processing-internal_supply-other end,
      'pending_settlements',coalesce((select sum(s.payable_amount)*100 from public.vendor_settlements s where s.status in ('pending','processing','disputed')),0))
    from totals t
  );
end
$$;

create function public.admin_add_catalog_settlement_adjustment(target uuid, adjustment_type text, signed_paise integer, reason text, request_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare s public.vendor_settlements%rowtype;
begin
  perform public.require_vendor_admin();
  if not coalesce(adjustment_type in ('return_adjustment','refund_adjustment','tax'),false)
    or signed_paise is null or signed_paise=0 or request_id is null or length(coalesce(btrim(reason),'')) not between 5 and 2000 then
    raise exception 'Enter an authorized adjustment and reason';
  end if;
  select * into strict s from public.vendor_settlements where id=target for update;
  perform public.require_vendor_admin(s.vendor_id);
  if s.status not in ('pending','disputed') or not exists (
    select from public.vendor_transactions t where t.catalog_settlement_id=target and t.transaction_type='earning'
  ) then raise exception 'Only unpaid catalogue settlement statements can be adjusted'; end if;
  if exists(select from public.vendor_transactions t where t.vendor_id=s.vendor_id and t.transaction_type=adjustment_type
    and t.source_reference='catalog:adjustment:'||request_id) then return; end if;
  if s.payable_amount+signed_paise/100.0<0 then raise exception 'The adjustment would make the payable amount negative'; end if;
  insert into public.vendor_transactions(vendor_id,transaction_type,amount,source_reference,catalog_settlement_id)
    values(s.vendor_id,adjustment_type,signed_paise/100.0,'catalog:adjustment:'||request_id,target);
  update public.vendor_settlements set gross_amount=gross_amount+greatest(signed_paise,0)/100.0,
    deductions_amount=deductions_amount+greatest(-(signed_paise::bigint),0)/100.0,
    payable_amount=payable_amount+signed_paise/100.0 where id=target;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'catalog.settlement_adjusted','vendor_settlements',target::text,
      jsonb_build_object('type',adjustment_type,'amount_paise',signed_paise,'reason',btrim(reason),'request_id',request_id));
end
$$;

create or replace function public.admin_catalog_settlement_statement(target uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_vendor_admin();
  return (
    select jsonb_build_object('id',s.id,'status',s.status,'gross',s.gross_amount,'payable',s.payable_amount,
      'payment_reference',s.payment_reference,'bank_confirmed_at',s.bank_confirmed_at,'orders',
      jsonb_agg(jsonb_build_object('id',t.id,'reference',coalesce(w.order_number,replace(t.transaction_type,'_',' ')),
        'amount',t.amount,'delivered_at',coalesce(w.delivered_at,t.occurred_at)) order by coalesce(w.delivered_at,t.occurred_at),t.id))
    from public.vendor_settlements s join public.vendor_transactions t on t.catalog_settlement_id=s.id
      left join public.vendor_orders w on w.id=t.vendor_order_id
    where s.id=target group by s.id
  );
end
$$;

create function public.admin_record_catalog_vendor_invoice(target uuid, invoice_number text, attachment text, correction_reason text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare w public.vendor_orders%rowtype;
begin
  perform public.require_vendor_admin();
  select * into strict w from public.vendor_orders where id=target and catalog_order_id is not null for update;
  perform public.require_vendor_admin(w.vendor_id);
  if length(coalesce(btrim(invoice_number),'')) not between 1 and 100 or attachment is null or
    split_part(attachment,'/',1)<>auth.uid()::text or not exists (
      select from storage.objects where bucket_id='return-attachments' and name=attachment and name like '%.pdf' and metadata->>'mimetype'='application/pdf'
    ) then raise exception 'Enter the supplier invoice number and attach its PDF'; end if;
  if w.vendor_invoice_number=btrim(invoice_number) and w.vendor_invoice_path=attachment then return; end if;
  if w.vendor_invoice_path is not null and length(coalesce(btrim(correction_reason),'')) not between 3 and 2000 then
    raise exception 'Record the reason for replacing the invoice';
  end if;
  update public.vendor_orders set vendor_invoice_number=btrim(invoice_number),vendor_invoice_path=attachment,
    vendor_invoice_received_at=now(),updated_at=now() where id=target;
  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
    values(auth.uid(),'catalog.vendor_invoice_recorded','vendor_orders',target::text,
      jsonb_build_object('number',w.vendor_invoice_number,'attachment',w.vendor_invoice_path),
      jsonb_build_object('number',btrim(invoice_number),'attachment',attachment,'correction_reason',nullif(btrim(correction_reason),'')));
end
$$;
revoke all on function public.admin_record_catalog_vendor_invoice(uuid,text,text,text) from public,anon,authenticated;
grant execute on function public.admin_record_catalog_vendor_invoice(uuid,text,text,text) to authenticated;

revoke all on function public.admin_save_catalog_order_expenses(uuid,text,jsonb),public.admin_catalog_contribution(date,date,text),
  public.admin_add_catalog_settlement_adjustment(uuid,text,integer,text,uuid) from public,anon,authenticated;
grant execute on function public.admin_save_catalog_order_expenses(uuid,text,jsonb),public.admin_catalog_contribution(date,date,text),
  public.admin_add_catalog_settlement_adjustment(uuid,text,integer,text,uuid) to authenticated;

commit;

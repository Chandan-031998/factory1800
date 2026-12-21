begin;

create table public.core_return_lines (
  return_id uuid not null references public.return_requests(id),
  item_id uuid not null references public.order_items(id),
  quantity integer not null check (quantity>0),
  refund_cap_paise integer not null check (refund_cap_paise>=0),
  disposition text check (disposition in ('saleable','quarantine','damaged','ineligible')),
  primary key(return_id,item_id)
);
create index core_return_lines_item on public.core_return_lines(item_id);
alter table public.core_return_lines enable row level security;
revoke all on public.core_return_lines from public,anon,authenticated;

alter function public.request_return(uuid,text,text,text,text[]) rename to core_request_return_record;
alter function public.review_return(uuid,text,text) rename to core_review_legacy_return;
alter function public.admin_record_catalog_refund(uuid,integer,text) rename to core_record_refund_ledger;
revoke all on function public.core_request_return_record(uuid,text,text,text,text[]),
  public.core_review_legacy_return(uuid,text,text),public.core_record_refund_ledger(uuid,integer,text) from public,anon,authenticated;

create function public.core_return_options(target uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if not exists(select 1 from public.orders where id=target and user_id=auth.uid()) then raise exception 'Order unavailable'; end if;
  if not exists(select 1 from public.core_fulfilments where order_id=target) then return null; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id',i.id,'product',i.product_name,'variant',i.variant_name,
    'available',case when public.commerce_setting_int('return_window_days',0)>0 and
      (select max(s.delivered_at) from public.shipments s where s.order_id=target and s.package_id is not null)
        +make_interval(days=>public.commerce_setting_int('return_window_days',0))>=now()
      then q.dispatched-coalesce((select sum(l.quantity) from public.core_return_lines l
        join public.return_requests r on r.id=l.return_id where l.item_id=i.id and r.status not in ('cancelled','rejected')),0)
      else 0 end)
    order by i.product_name,i.id) from public.core_parcel_quantities(target) q
    join public.order_items i on i.id=q.item_id where q.active>0),'[]'::jsonb);
end
$$;

create function public.request_return(p_order_id uuid,p_type text,p_reason text,p_details text default null,p_attachments text[] default '{}')
returns public.return_requests language plpgsql security definer set search_path='' as $$
begin
  if exists(select 1 from public.core_fulfilments f join public.orders o on o.id=f.order_id
    where o.id=p_order_id and o.user_id=auth.uid()) then raise exception 'Select return items and quantities'; end if;
  return public.core_request_return_record(p_order_id,p_type,p_reason,p_details,p_attachments);
end
$$;

create function public.core_request_item_return(target uuid, reason text, details text, attachments text[], items jsonb)
returns public.return_requests language plpgsql security definer set search_path='' as $$
declare
  o public.orders%rowtype;
  r public.return_requests%rowtype;
  prior jsonb;
  entry record;
  units integer;
  selected_units integer:=0;
  completed_units integer;
  cancelled_units integer;
  tax bigint;
  discount bigint;
  delivered_at timestamptz;
begin
  select * into o from public.orders where id=target and user_id=auth.uid() for update;
  if not found or not exists(select 1 from public.core_fulfilments where order_id=target) then raise exception 'Order unavailable'; end if;
  if jsonb_typeof(items) is distinct from 'object' or items='{}'::jsonb or octet_length(items::text)>18000 then
    raise exception 'Select eligible items and quantities';
  end if;
  if o.status='return_requested' then
    select * into r from public.return_requests where order_id=target and status in ('requested','approved','received');
    select jsonb_object_agg(item_id,quantity) into prior from public.core_return_lines where return_id=r.id;
    if (prior,r.reason,r.details,r.attachment_paths) is not distinct from (items,btrim(reason),details,coalesce(attachments,'{}')) then return r; end if;
    raise exception 'Resolve the open return before requesting another';
  end if;
  select max(s.delivered_at) into delivered_at from public.shipments s where s.order_id=target and s.package_id is not null;
  if delivered_at is null or delivered_at+make_interval(days=>public.commerce_setting_int('return_window_days',0))<now()
  then raise exception 'return_window_closed'; end if;
  r:=public.core_request_return_record(target,'return',reason,details,attachments);
  for entry in select i.*,q.dispatched,w.value from jsonb_each_text(items) w
    left join public.order_items i on i.id=w.key::uuid and i.order_id=target and i.cancelled_at is null
    left join public.core_parcel_quantities(target) q on q.item_id=i.id
  loop
    units:=entry.value::integer;
    select coalesce(sum(l.quantity),0) into completed_units from public.core_return_lines l
      join public.return_requests r0 on r0.id=l.return_id where l.item_id=entry.id and r0.status='completed';
    if entry.id is null or units is null or units<1 or completed_units+units>entry.dispatched then
      raise exception 'Return quantity exceeds eligible delivered units';
    end if;
    cancelled_units:=entry.quantity-entry.dispatched;
    tax:=coalesce((entry.product_snapshot->>'tax_paise')::integer,0);
    discount:=entry.discount_paise;
    insert into public.core_return_lines(return_id,item_id,quantity,refund_cap_paise)
      values(r.id,entry.id,units,entry.unit_price_paise::bigint*units
        + tax*(cancelled_units+completed_units+units)/entry.quantity-tax*(cancelled_units+completed_units)/entry.quantity
        - discount*(cancelled_units+completed_units+units)/entry.quantity+discount*(cancelled_units+completed_units)/entry.quantity);
    selected_units:=selected_units+units;
  end loop;
  -- Shipping is eligible only when the entire delivery is returned in one request.
  if selected_units=(select sum(active) from public.core_parcel_quantities(target)) then
    update public.core_return_lines set refund_cap_paise=refund_cap_paise+o.shipping_paise
      where return_id=r.id and item_id=(select item_id from public.core_return_lines where return_id=r.id order by item_id limit 1);
  end if;
  return r;
end
$$;

create function public.core_return_can_review() returns boolean
language sql stable security definer set search_path='' as $$
  select auth.uid() is not null and coalesce(auth.jwt()->>'aal','')='aal2'
    and (public.core_can_manage_orders() or public.has_permission('support.manage'))
$$;

create function public.core_return_case(target uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if not public.core_return_can_review() then raise exception 'insufficient_privilege' using errcode='42501'; end if;
  if not exists(select 1 from public.return_requests r join public.core_fulfilments f on f.order_id=r.order_id where r.id=target)
  then return null; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id',i.id,'product',i.product_name,'variant',i.variant_name,
    'quantity',l.quantity,'disposition',l.disposition,'refund_cap_paise',l.refund_cap_paise)
    order by i.product_name,i.id) from public.core_return_lines l join public.order_items i on i.id=l.item_id
    where l.return_id=target),'[]'::jsonb);
end
$$;

create function public.review_return(p_return_id uuid,p_status text,p_note text default null)
returns public.return_requests language plpgsql security definer set search_path='' as $$
declare r public.return_requests%rowtype; prev text;
begin
  if not (public.is_administrator() or public.has_permission('orders.manage') or public.has_permission('support.manage'))
  then raise exception 'insufficient_privilege' using errcode='42501'; end if;
  select * into strict r from public.return_requests where id=p_return_id;
  if not exists(select 1 from public.core_fulfilments where order_id=r.order_id) then
    return public.core_review_legacy_return(p_return_id,p_status,p_note);
  end if;
  if not public.core_return_can_review() then raise exception 'insufficient_privilege' using errcode='42501'; end if;
  perform 1 from public.orders where id=r.order_id for update;
  select * into strict r from public.return_requests where id=p_return_id for update;
  prev:=r.status;
  if prev=p_status then return r; end if;
  if p_status is null or (prev,p_status) not in (
    ('requested','approved'),('requested','rejected'),('requested','cancelled'),
    ('approved','received'),('approved','cancelled'),('received','completed'))
    or length(coalesce(btrim(p_note),'')) not between 3 and 2000
    or (p_status in ('received','completed') and not public.core_can_manage_orders()) then
    raise exception 'Enter a decision note and select an authorized return transition';
  end if;
  if p_status='completed' and exists(select 1 from public.core_return_lines where return_id=r.id and disposition is null) then
    raise exception 'Inspect and record disposition for all received items';
  end if;
  update public.return_requests set status=p_status,updated_at=now() where id=r.id returning * into r;
  if p_status='completed' then
    if exists(select 1 from public.core_parcel_quantities(r.order_id) q where q.active>coalesce((
      select sum(l.quantity) from public.core_return_lines l join public.return_requests x on x.id=l.return_id
      where l.item_id=q.item_id and x.status='completed'),0)) then
      update public.orders set status='delivered' where id=r.order_id;
    else
      update public.orders set status='returned',fulfilment_status='returned' where id=r.order_id;
    end if;
  elsif p_status in ('rejected','cancelled') then
    update public.orders set status='delivered' where id=r.order_id;
  end if;
  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
    values(auth.uid(),'core.return_review','return_requests',r.id::text,jsonb_build_object('status',prev),
      jsonb_build_object('status',p_status,'note',btrim(p_note)));
  insert into public.notifications(user_id,type,title,body,data)
    values(r.user_id,'return.status','Return request '||p_status,'Your return request is now '||p_status||'.',
      jsonb_build_object('return_id',r.id,'order_id',r.order_id));
  return r;
end
$$;

create function public.core_return_disposition(target uuid, item uuid, operation uuid, decision text, note text)
returns void language plpgsql security definer set search_path='' as $$
declare r public.return_requests%rowtype; l public.core_return_lines%rowtype; i public.order_items%rowtype;
  payload jsonb:=jsonb_build_object('return_id',target,'item_id',item,'disposition',decision,'note',note);
begin
  if not public.core_can_manage_orders() then raise exception 'insufficient_privilege' using errcode='42501'; end if;
  if operation is null or decision is null or decision not in ('saleable','quarantine','damaged','ineligible')
    or length(coalesce(btrim(note),'')) not between 4 and 2000 then raise exception 'Record inspection and disposition evidence'; end if;
  select * into strict r from public.return_requests where id=target;
  perform 1 from public.orders where id=r.order_id for update;
  if exists(select 1 from public.core_fulfilment_events e where e.operation_id=operation and e.actor_id=auth.uid()
    and e.order_id=r.order_id and e.action='return_disposition' and e.details=payload) then return; end if;
  select * into strict r from public.return_requests where id=target for update;
  select * into strict l from public.core_return_lines where return_id=target and item_id=item;
  select * into strict i from public.order_items where id=item;
  if r.status<>'received' or l.disposition is not null then raise exception 'Return line is unavailable for disposition'; end if;
  if decision='saleable' then
    perform 1 from public.products where id=i.product_id for share;
    if exists(select 1 from public.catalog_vendor_assignments where product_id=i.product_id and ended_at is null)
      or not exists(select 1 from public.product_variants where id=i.variant_id and is_active) then
      raise exception 'This stock requires quarantine or manual reconciliation';
    end if;
    update public.inventory set quantity_on_hand=quantity_on_hand+l.quantity where variant_id=i.variant_id;
    if not found then raise exception 'Inventory reconciliation required'; end if;
    insert into public.inventory_transactions(variant_id,transaction_type,quantity_delta,reference_type,
      reference_id,idempotency_key,note,created_by)
      values(i.variant_id,'return',l.quantity,'return_request',r.id,'core:return:'||r.id||':'||item,
        'Inspected saleable return',auth.uid());
  end if;
  update public.core_return_lines set disposition=decision where return_id=target and item_id=item;
  insert into public.core_fulfilment_events(operation_id,order_id,actor_id,action,previous_state,new_state,details,result)
    values(operation,r.order_id,auth.uid(),'return_disposition','received',decision,payload,'{}'::jsonb);
end
$$;

create or replace function public.core_record_refund_ledger(target uuid, amount_paise integer, refund_reference text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  request public.return_requests%rowtype;
  parent public.orders%rowtype;
  original public.payments%rowtype;
  already_refunded bigint;
  record_id uuid;
  new_status public.payment_status;
  ref text := lower(btrim(refund_reference));
begin
  perform public.require_vendor_admin();
  if amount_paise is null or amount_paise<=0 or length(coalesce(ref,'')) not between 4 and 180 then raise exception 'Enter an amount and confirmed payment reference'; end if;
  select * into strict request from public.return_requests where id=target;
  select * into strict parent from public.orders where id=request.order_id for update;
  select * into strict request from public.return_requests where id=target for update;
  if request.request_type<>'return' or request.status not in ('received','completed') then raise exception 'Inspect the approved return before recording a refund'; end if;
  if exists(select from public.refunds r where r.return_request_id=target and r.status='refunded') then
    if exists(select from public.refunds r where r.return_request_id=target and r.provider_refund_id=ref and r.amount_paise=$2) then return; end if;
    raise exception 'A refund is already recorded for this return';
  end if;
  select * into strict original from public.payments p where p.order_id=parent.id and p.status='paid' for update;
  select coalesce(sum(r.amount_paise),0) into already_refunded from public.refunds r
    where r.payment_id=original.id and r.status in ('paid','refunded');
  if amount_paise::bigint+already_refunded>least(original.amount_paise,parent.total_paise) then
    raise exception 'Refund exceeds the verified amount collected';
  end if;
  insert into public.refunds(order_id,payment_id,return_request_id,provider_refund_id,idempotency_key,amount_paise,status,reason)
    values(parent.id,original.id,target,ref,'catalog:return:'||target,amount_paise,'refunded',request.reason)
    returning id into record_id;
  new_status:=case when amount_paise::bigint+already_refunded=parent.total_paise
    then 'refunded'::public.payment_status else 'partially_refunded'::public.payment_status end;
  update public.return_requests set refund_status='refunded',updated_at=now() where id=target;
  update public.orders set payment_status=new_status where id=parent.id;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'catalog.refund_confirmed','refunds',record_id::text,jsonb_build_object('reference',ref,'amount_paise',amount_paise));
  insert into public.notifications(user_id,type,title,body,data)
    values(parent.user_id,'refund.confirmed','Refund recorded','Factory1800 recorded the confirmed refund.',
      jsonb_build_object('order_id',parent.id,'return_id',target,'amount_paise',amount_paise));
end
$$;

create function public.admin_record_catalog_refund(target uuid, amount_paise integer, refund_reference text)
returns void language plpgsql security definer set search_path='' as $$
declare r public.return_requests%rowtype;
begin
  perform public.require_vendor_admin();
  select * into strict r from public.return_requests where id=target;
  if exists(select 1 from public.core_fulfilments where order_id=r.order_id) then
    perform 1 from public.orders where id=r.order_id for update;
    select * into strict r from public.return_requests where id=target for update;
    if r.status<>'completed' or amount_paise>coalesce((select sum(refund_cap_paise)
      from public.core_return_lines where return_id=target and disposition in ('saleable','quarantine','damaged')),0) then
      raise exception 'Refund exceeds inspected eligible returns';
    end if;
  end if;
  perform public.core_record_refund_ledger(target,amount_paise,refund_reference);
end
$$;

create function public.core_return_evidence_visible(path text) returns boolean
language sql stable security definer set search_path='' as $$
  select not exists(select 1 from public.return_requests r join public.core_fulfilments f on f.order_id=r.order_id
    where r.attachment_paths @> array[path]) or split_part(path,'/',1)=auth.uid()::text or public.core_return_can_review()
$$;

create function public.core_return_evidence_unsubmitted(path text) returns boolean
language sql stable security definer set search_path='' as $$
  select not exists(select 1 from public.return_requests r join public.core_fulfilments f on f.order_id=r.order_id
    where r.attachment_paths @> array[path])
$$;

create policy core_return_evidence_keep on storage.objects as restrictive for delete to authenticated
  using (bucket_id<>'return-attachments' or public.core_return_evidence_unsubmitted(name));
create policy core_return_evidence_freeze on storage.objects as restrictive for update to authenticated
  using (bucket_id<>'return-attachments' or public.core_return_evidence_unsubmitted(name))
  with check (bucket_id<>'return-attachments' or public.core_return_evidence_unsubmitted(name));

create policy core_return_evidence_aal on storage.objects as restrictive for select to authenticated
  using (bucket_id<>'return-attachments' or public.core_return_evidence_visible(name));
create policy core_return_support_evidence on storage.objects for select to authenticated using (
  bucket_id='return-attachments' and public.core_return_can_review() and exists(
    select 1 from public.return_requests r where r.attachment_paths @> array[objects.name]));
create policy core_return_support_read on public.return_requests for select to authenticated using (
  public.core_return_can_review() and public.has_permission('support.manage'));

revoke all on function public.core_return_options(uuid),public.request_return(uuid,text,text,text,text[]),
  public.core_request_item_return(uuid,text,text,text[],jsonb),public.core_return_can_review(),public.core_return_case(uuid),
  public.review_return(uuid,text,text),public.core_return_disposition(uuid,uuid,uuid,text,text),
  public.admin_record_catalog_refund(uuid,integer,text),public.core_return_evidence_visible(text),public.core_return_evidence_unsubmitted(text) from public,anon,authenticated;
grant execute on function public.core_return_options(uuid),public.request_return(uuid,text,text,text,text[]),
  public.core_request_item_return(uuid,text,text,text[],jsonb),public.core_return_can_review(),public.core_return_case(uuid),
  public.review_return(uuid,text,text),public.core_return_disposition(uuid,uuid,uuid,text,text),
  public.admin_record_catalog_refund(uuid,integer,text),public.core_return_evidence_visible(text),public.core_return_evidence_unsubmitted(text) to authenticated;

commit;

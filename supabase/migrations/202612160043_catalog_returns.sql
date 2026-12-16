begin;

alter table public.return_requests
  add column reverse_carrier text,
  add column reverse_tracking_reference text,
  add column reverse_scheduled_at timestamptz,
  add column reverse_picked_up_at timestamptz;

alter table public.vendor_return_cases add column catalog_return_request_id uuid references public.return_requests(id) on delete restrict;
create unique index vendor_catalog_return_case_per_line on public.vendor_return_cases(catalog_return_request_id,vendor_order_item_id)
  where catalog_return_request_id is not null;

create or replace function public.request_return(p_order_id uuid,p_type text,p_reason text,p_details text default null,p_attachments text[] default '{}')
returns public.return_requests language plpgsql security definer set search_path = '' as $$
declare
  buyer uuid := auth.uid();
  parent public.orders%rowtype;
  request public.return_requests%rowtype;
  days integer := public.commerce_setting_int('return_window_days',0);
  path text;
  delivery timestamptz;
begin
  select * into parent from public.orders where id=p_order_id and user_id=buyer for update;
  if not found then raise exception 'order_not_returnable'; end if;
  if p_type is null or p_type not in ('return','exchange') or length(coalesce(btrim(p_reason),'')) not between 3 and 2000
    or length(p_details)>10000 or coalesce(cardinality(p_attachments),0)>10 then raise exception 'invalid_return_request'; end if;
  if parent.status='return_requested' then
    select * into request from public.return_requests where order_id=parent.id and user_id=buyer
      and status in ('requested','approved','received') order by created_at desc limit 1;
    if found then return request; end if;
  end if;
  if parent.status<>'delivered' then raise exception 'order_not_returnable'; end if;
  select coalesce(max(h.created_at),parent.updated_at) into delivery from public.order_status_history h where h.order_id=parent.id and h.to_status='delivered';
  if days<=0 or delivery+make_interval(days=>days)<now() then raise exception 'return_window_closed'; end if;
  foreach path in array coalesce(p_attachments,'{}') loop
    if path is null or split_part(path,'/',1)<>buyer::text or not exists (
      select from storage.objects obj where obj.bucket_id='return-attachments' and obj.name=path
    ) then raise exception 'Invalid return attachment' using errcode='42501'; end if;
  end loop;
  insert into public.return_requests(order_id,user_id,request_type,reason,details,attachment_paths)
    values(parent.id,buyer,p_type,btrim(p_reason),p_details,coalesce(p_attachments,'{}')) returning * into request;
  insert into public.vendor_return_cases(vendor_id,vendor_order_item_id,reason,catalog_return_request_id)
    select w.vendor_id,i.id,'Customer requested a product '||p_type,request.id from public.vendor_orders w
    join public.vendor_order_items i on i.vendor_order_id=w.id
    where w.catalog_order_id=parent.id and w.status='delivered' and i.status='delivered';
  insert into public.vendor_notifications(vendor_id,title,body,destination)
    select distinct v.vendor_id,'Customer return request',parent.order_number,'/returns'
    from public.vendor_return_cases v where v.catalog_return_request_id=request.id;
  update public.orders set status='return_requested' where id=parent.id;
  insert into public.notifications(user_id,type,title,body,data)
    values(buyer,'return.requested','Return request received','Your request is awaiting review.',
      jsonb_build_object('return_id',request.id,'order_id',parent.id));
  return request;
end
$$;

create function public.catalog_vendor_return_response(target uuid,response text)
returns void language plpgsql security definer set search_path = '' as $$
declare entry public.vendor_return_cases%rowtype;
begin
  if length(coalesce(btrim(response),'')) not between 3 and 2000 then raise exception 'Enter a response'; end if;
  select * into strict entry from public.vendor_return_cases where id=target and catalog_return_request_id is not null for update;
  if not coalesce(public.is_vendor_member(entry.vendor_id),false)
    or not exists (select from public.vendors v where v.id=entry.vendor_id and v.status='approved') then
    raise exception 'Return case unavailable' using errcode='42501';
  end if;
  if entry.status not in ('requested','vendor_review') then raise exception 'Return case has already been reviewed'; end if;
  if entry.recommendation is not distinct from btrim(response) then return; end if;
  update public.vendor_return_cases set recommendation=btrim(response),status='vendor_review',updated_at=now() where id=target;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'catalog.vendor_return_response','vendor_return_cases',target::text,jsonb_build_object('response',btrim(response)));
  insert into public.notifications(user_id,type,title,body,data)
    select ur.user_id,'catalog.vendor_return_response','Vendor responded to a return','Review the response in Returns & Refunds.',
      jsonb_build_object('url','/admin/returns?selected='||entry.catalog_return_request_id)
    from public.user_roles ur join public.roles r on r.id=ur.role_id where r.code='admin';
end
$$;

create or replace function public.review_return(p_return_id uuid,p_status text,p_note text default null)
returns public.return_requests language plpgsql security definer set search_path = '' as $$
declare
  request public.return_requests%rowtype;
  parent public.orders%rowtype;
  allowed boolean;
begin
  if not public.is_administrator() and not public.has_permission('orders.manage') and not public.has_permission('support.manage') then
    raise exception 'insufficient_privilege' using errcode='42501';
  end if;
  select * into strict request from public.return_requests where id=p_return_id;
  select * into strict parent from public.orders where id=request.order_id for update;
  select * into strict request from public.return_requests where id=p_return_id for update;
  if request.status=p_status then return request; end if;
  allowed:=case request.status when 'requested' then p_status in ('approved','rejected','cancelled')
    when 'approved' then p_status in ('received','cancelled')
    when 'received' then p_status in ('completed','rejected') else false end;
  if not coalesce(allowed,false) or length(p_note)>2000 then raise exception 'Invalid return transition'; end if;
  if p_status='received' and length(coalesce(btrim(p_note),''))<3 then raise exception 'Record item condition and inspection details'; end if;
  update public.return_requests set status=p_status,updated_at=now() where id=request.id returning * into request;
  update public.vendor_return_cases set status=case when p_status='completed' then 'closed' when p_status='cancelled' then 'rejected' else p_status end,
    updated_at=now() where catalog_return_request_id=request.id;
  if p_status in ('rejected','cancelled') and parent.status='return_requested' then
    update public.orders set status='delivered' where id=parent.id;
  elsif p_status='completed' and parent.status='return_requested' then
    update public.orders set status='returned',fulfilment_status='returned' where id=parent.id;
  end if;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'catalog.return_review','return_requests',request.id::text,jsonb_build_object('status',p_status,'note',nullif(btrim(p_note),'')));
  insert into public.notifications(user_id,type,title,body,data)
    values(request.user_id,'return.status','Return request '||p_status,'Your return request is now '||p_status||'.',jsonb_build_object('return_id',request.id));
  return request;
end
$$;

create function public.admin_catalog_return_pickup(target uuid, operation text, carrier text default null,
  tracking_reference text default null, pickup_at timestamptz default null)
returns void language plpgsql security definer set search_path = '' as $$
declare r public.return_requests%rowtype;
begin
  perform public.require_vendor_admin();
  select * into strict r from public.return_requests where id=target;
  perform from public.orders where id=r.order_id for update;
  select * into strict r from public.return_requests where id=target for update;
  if r.status<>'approved' then raise exception 'Approve the return before arranging a pickup'; end if;
  case operation
    when 'schedule' then
      if r.reverse_picked_up_at is not null or pickup_at is null or pickup_at<=now()
        or length(coalesce(btrim(carrier),'')) not between 1 and 120 or length(coalesce(btrim(tracking_reference),'')) not between 1 and 160
        then raise exception 'Enter a future pickup, carrier and tracking reference'; end if;
      if (r.reverse_carrier,r.reverse_tracking_reference,r.reverse_scheduled_at) is not distinct from (btrim(carrier),btrim(tracking_reference),pickup_at) then return; end if;
      update public.return_requests set reverse_carrier=btrim(carrier),reverse_tracking_reference=btrim(tracking_reference),
        reverse_scheduled_at=pickup_at,updated_at=now() where id=target;
    when 'picked_up' then
      if r.reverse_picked_up_at is not null then return; end if;
      if r.reverse_scheduled_at is null then raise exception 'Schedule the pickup before recording handover'; end if;
      update public.return_requests set reverse_picked_up_at=now(),updated_at=now() where id=target;
      update public.vendor_return_cases set status='picked_up',updated_at=now() where catalog_return_request_id=target and status='approved';
    else raise exception 'Unknown return pickup operation';
  end case;
  insert into public.notifications(user_id,type,title,body,data)
    values(r.user_id,'return.pickup',case when operation='schedule' then 'Return pickup scheduled' else 'Return collected' end,
      case when operation='schedule' then btrim(carrier)||' · '||btrim(tracking_reference) else 'The return parcel is being transported for inspection.' end,
      jsonb_build_object('return_id',r.id,'order_id',r.order_id,'pickup_at',pickup_at));
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'catalog.reverse_pickup_'||operation,'return_requests',target::text,
      jsonb_build_object('carrier',carrier,'tracking_reference',tracking_reference,'pickup_at',pickup_at));
end
$$;
revoke all on function public.admin_catalog_return_pickup(uuid,text,text,text,timestamptz) from public,anon,authenticated;
grant execute on function public.admin_catalog_return_pickup(uuid,text,text,text,timestamptz) to authenticated;

create function public.admin_catalog_return_cases(target uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_vendor_admin();
  return coalesce((select jsonb_agg(jsonb_build_object('id',x.id,'status',x.status,
    'vendor',v.store_name,'product',i.product_name,'response',x.recommendation) order by v.store_name,x.id)
    from public.vendor_return_cases x join public.vendors v on v.id=x.vendor_id
      join public.vendor_order_items i on i.id=x.vendor_order_item_id
    where x.catalog_return_request_id=target),'[]'::jsonb);
end
$$;

create function public.admin_record_catalog_refund(target uuid, amount_paise integer, refund_reference text)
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
    if exists(select from public.refunds r where r.return_request_id=target and r.provider_refund_id=ref and r.amount_paise=admin_record_catalog_refund.amount_paise) then return; end if;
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

revoke all on function public.catalog_vendor_return_response(uuid,text),public.admin_catalog_return_cases(uuid),
  public.admin_record_catalog_refund(uuid,integer,text) from public,anon,authenticated;
grant execute on function public.catalog_vendor_return_response(uuid,text),public.admin_catalog_return_cases(uuid),
  public.admin_record_catalog_refund(uuid,integer,text) to authenticated;

commit;

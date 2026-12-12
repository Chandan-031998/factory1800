-- Read models for Seller Central operations and administrator support replies.
begin;

create function public.admin_vendor_operational_list(resource text, target uuid default null, q text default '',
  page_number integer default 1, page_size integer default 25)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare
  source_sql text;
  fields text;
  filter_field text;
  result jsonb;
begin
  perform public.require_vendor_admin();
  if page_number not between 1 and 100000 or page_size not between 1 and 100 or length(q)>120 then
    raise exception 'Invalid search or pagination' using errcode='22023';
  end if;
  -- The caller can select only these explicit projections. No confidential address,
  -- buyer contact, confidential quote costing, support body or private path is returned.
  case resource
    when 'products' then
      fields := 'x.id,x.vendor_id,v.store_name,x.name,x.sku,x.brand,c.name as category,x.vendor_price,x.suggested_price,x.marketplace_price_paise/100.0 as marketplace_price,''INR'' as currency,x.available_quantity,x.approval_status as status,x.submitted_at,x.created_at';
      source_sql := 'public.vendor_products x join public.vendors v on v.id=x.vendor_id left join public.categories c on c.id=x.category_id';
      filter_field := 'x.vendor_id';
    when 'inventory' then
      fields := 'x.id,x.vendor_id,v.store_name,x.name,x.sku,c.name as category,x.available_quantity,x.low_stock_threshold,x.updated_at,x.created_at,
        case when x.available_quantity=0 then ''out_of_stock'' when x.available_quantity<=x.low_stock_threshold then ''low_stock'' else ''in_stock'' end as status';
      source_sql := 'public.vendor_products x join public.vendors v on v.id=x.vendor_id left join public.categories c on c.id=x.category_id';
      filter_field := 'x.vendor_id';
    when 'orders' then
      fields := 'x.id,x.vendor_id,v.store_name,x.order_number,x.source_order_reference,x.payment_status,x.status,x.currency,x.vendor_earnings,x.created_at';
      source_sql := 'public.vendor_orders x join public.vendors v on v.id=x.vendor_id';
      filter_field := 'x.vendor_id';
    when 'custom-requests' then
      fields := 'x.id,x.vendor_id,v.store_name,x.source_request_reference,c.name as category,x.quantity,x.expected_delivery_date,x.status,x.created_at';
      source_sql := 'public.vendor_custom_requests x join public.vendors v on v.id=x.vendor_id left join public.categories c on c.id=x.category_id';
      filter_field := 'x.vendor_id';
    when 'quotations' then
      fields := 'x.id,x.vendor_id,v.store_name,x.custom_request_id,x.proposed_customer_price,x.currency,
        x.estimated_delivery_days,x.valid_until,x.status,x.created_at';
      source_sql := 'public.vendor_quotes x join public.vendors v on v.id=x.vendor_id';
      filter_field := 'x.vendor_id';
    when 'shipping' then
      fields := 'x.id,o.vendor_id,v.store_name,o.order_number,o.source_order_reference,x.fulfilment_type,x.provider_code,
        x.awb_number,x.dispatch_at,x.expected_delivery_at,x.status,x.created_at';
      source_sql := 'public.vendor_shipments x join public.vendor_orders o on o.id=x.vendor_order_id join public.vendors v on v.id=o.vendor_id';
      filter_field := 'o.vendor_id';
    when 'returns' then
      fields := 'x.id,x.vendor_id,v.store_name,x.vendor_order_item_id,x.reason,x.recommendation,x.status,x.created_at';
      source_sql := 'public.vendor_return_cases x join public.vendors v on v.id=x.vendor_id';
      filter_field := 'x.vendor_id';
    when 'commissions' then
      fields := 'x.id,x.vendor_id,v.store_name,c.name as category,p.name as product,x.scope,x.calculation_type,
        x.percentage_rate,x.fixed_amount,x.effective_from,x.effective_to,x.version,x.is_active,x.created_at';
      source_sql := 'public.commission_rules x left join public.vendors v on v.id=x.vendor_id left join public.categories c on c.id=x.category_id left join public.vendor_products p on p.id=x.vendor_product_id';
      filter_field := 'x.vendor_id';
    when 'settlements' then
      fields := 'x.id,x.vendor_id,v.store_name,x.cycle_start,x.cycle_end,x.currency,x.gross_amount,x.deductions_amount,
        x.payable_amount,x.status,x.processed_at,x.created_at';
      source_sql := 'public.vendor_settlements x join public.vendors v on v.id=x.vendor_id';
      filter_field := 'x.vendor_id';
    when 'promotions' then
      fields := 'x.id,x.vendor_id,v.store_name,p.name as product,x.request_type,x.status,x.submitted_at,x.created_at';
      source_sql := 'public.vendor_promotion_requests x join public.vendors v on v.id=x.vendor_id left join public.vendor_products p on p.id=x.vendor_product_id';
      filter_field := 'x.vendor_id';
    when 'support' then
      fields := 'x.id,x.vendor_id,v.store_name,x.subject,x.category,x.priority,x.status,x.created_at,x.updated_at';
      source_sql := 'public.vendor_support_tickets x join public.vendors v on v.id=x.vendor_id';
      filter_field := 'x.vendor_id';
    else raise exception 'Unknown vendor resource' using errcode='22023';
  end case;
  execute format('with matches as (
    select s.* from (select %s from %s where ($1 is null or %s=$1)) s
    where ($2='''' or position(lower(btrim($2)) in lower(to_jsonb(s)::text))>0)
  ), page_rows as (
    select * from matches order by created_at desc,id offset ($3-1)*$4 limit $4
  )
  select jsonb_build_object(''count'',(select count(*) from matches),
    ''rows'',coalesce((select jsonb_agg(to_jsonb(page_rows) order by created_at desc,id) from page_rows),''[]''))',
    fields,source_sql,filter_field)
  into result using target,q,page_number,page_size;
  return result;
end
$$;

create function public.admin_vendor_product_detail(target uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare result jsonb;
begin
  perform public.require_vendor_admin();
  select jsonb_build_object(
    'product',to_jsonb(p) - 'primary_image_path' || jsonb_build_object('store_name',v.store_name,'category_name',c.name),
    'attributes',coalesce((select jsonb_agg(jsonb_build_object('key',a.attribute_key,'label',a.name,'value',pa.value,'unit',a.unit)
      order by a.display_order,a.name) from public.vendor_product_attributes pa
      join public.category_attributes a on a.id=pa.attribute_id where pa.product_id=p.id),'[]'),
    'variants',coalesce((select jsonb_agg(to_jsonb(vp) order by vp.sku) from public.vendor_product_variants vp where vp.product_id=p.id),'[]'),
    'media_count',(select count(*) from public.vendor_product_media m where m.product_id=p.id),
    'stock_history',coalesce((select jsonb_agg(to_jsonb(m) order by m.created_at desc) from (
      select id,variant_id,quantity_delta,reason,created_at from public.vendor_inventory_movements
      where product_id=p.id order by created_at desc limit 100
    ) m),'[]')
  ) into strict result
  from public.vendor_products p join public.vendors v on v.id=p.vendor_id
  left join public.categories c on c.id=p.category_id where p.id=target;
  return result;
end
$$;

create function public.admin_vendor_order_detail(target uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare result jsonb;
begin
  perform public.require_vendor_admin();
  select jsonb_build_object(
    'order',jsonb_build_object('id',o.id,'vendor_id',v.id,'store_name',v.store_name,
      'order_number',o.order_number,'source_order_reference',o.source_order_reference,'payment_status',o.payment_status,
      'status',o.status,'currency',o.currency,'vendor_earnings',o.vendor_earnings,'created_at',o.created_at),
    'items',coalesce((select jsonb_agg(to_jsonb(i) - 'image_path' order by i.id)
      from public.vendor_order_items i where i.vendor_order_id=o.id),'[]'),
    'history',coalesce((select jsonb_agg(to_jsonb(h) order by h.created_at desc)
      from public.vendor_order_status_history h where h.vendor_order_id=o.id),'[]'),
    'shipments',coalesce((select jsonb_agg(to_jsonb(s) - 'tracking_url' order by s.created_at desc)
      from public.vendor_shipments s where s.vendor_order_id=o.id),'[]')
  ) into strict result
  from public.vendor_orders o join public.vendors v on v.id=o.vendor_id where o.id=target;
  return result;
end
$$;

create function public.guard_vendor_support_message()
returns trigger language plpgsql set search_path = ''
as $$
begin
  if current_user in ('authenticated','anon') then
    if tg_op in ('UPDATE','DELETE') and old.author_id is distinct from auth.uid() then
      raise exception 'Only the message author may change this reply' using errcode='42501';
    end if;
    if tg_op <> 'DELETE' and new.author_id is distinct from auth.uid() then
      raise exception 'Support reply author must match the signed-in account' using errcode='42501';
    end if;
    if tg_op='UPDATE' and new.ticket_id is distinct from old.ticket_id then
      raise exception 'The support thread cannot change' using errcode='42501';
    end if;
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end
$$;

create trigger guard_vendor_support_message before insert or update or delete on public.vendor_support_messages
for each row execute function public.guard_vendor_support_message();

create function public.admin_vendor_support_thread(target uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare result jsonb;
begin
  perform public.require_vendor_admin();
  select jsonb_build_object(
    'ticket', to_jsonb(t) || jsonb_build_object('store_name',v.store_name),
    'messages',coalesce((select jsonb_agg(jsonb_build_object('id',m.id,'body',m.body,'author_id',m.author_id,
      'created_at',m.created_at,'has_attachment',m.attachment_path is not null) order by m.created_at,m.id)
      from public.vendor_support_messages m where m.ticket_id=t.id),'[]')
  ) into strict result
  from public.vendor_support_tickets t join public.vendors v on v.id=t.vendor_id where t.id=target;
  return result;
end
$$;

create function public.admin_update_vendor_support(target uuid, body text, priority text, state text)
returns void language plpgsql security definer set search_path = ''
as $$
declare
  ticket public.vendor_support_tickets;
  updated public.vendor_support_tickets;
  reply text := nullif(btrim(body),'');
begin
  perform public.require_vendor_admin();
  select * into strict ticket from public.vendor_support_tickets where id=target for update;
  perform public.require_vendor_admin(ticket.vendor_id);
  if priority not in ('low','normal','high','urgent') or state not in ('open','in_progress','resolved','closed')
    or priority is null or state is null or length(reply)>4000 then
    raise exception 'Invalid priority, status or reply' using errcode='22023';
  end if;
  if ticket.priority=priority and ticket.status=state and reply is null then
    raise exception 'Enter a reply or change the ticket status or priority' using errcode='22023';
  end if;
  update public.vendor_support_tickets t set priority=admin_update_vendor_support.priority,status=state,updated_at=now()
  where id=target returning * into updated;
  if reply is not null then
    insert into public.vendor_support_messages(ticket_id,author_id,body) values(target,auth.uid(),reply);
  end if;
  insert into public.vendor_notifications(vendor_id,title,body)
    values(ticket.vendor_id,case when reply is null then 'Support ticket updated' else 'New support reply' end,
      'Open your Seller Central support ticket to see the latest update.');
  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
    values(auth.uid(),'vendor.support_update','vendor_support_tickets',target::text,
    jsonb_build_object('status',ticket.status,'priority',ticket.priority),
    jsonb_build_object('vendor_id',ticket.vendor_id,'status',updated.status,'priority',updated.priority,'replied',reply is not null));
end
$$;

create function public.admin_adjust_vendor_inventory(target uuid, delta integer, reason text)
returns integer language plpgsql security definer set search_path=''
as $$
declare
  owner_id uuid;
  submission public.vendor_products;
  total bigint;
begin
  perform public.require_vendor_admin();
  select vendor_id into strict owner_id from public.vendor_products where id=target;
  perform public.require_vendor_admin(owner_id);
  perform 1 from public.vendors where id=owner_id for update;
  select * into strict submission from public.vendor_products where id=target and vendor_id=owner_id for update;
  reason := nullif(btrim(reason),'');
  if delta is null or delta=0 or reason is null or length(reason)>2000 then
    raise exception 'Enter a nonzero stock change and a reason of up to 2,000 characters' using errcode='22023';
  end if;
  if submission.approval_status='archived' then raise exception 'Archived stock cannot be adjusted'; end if;
  total := submission.available_quantity::bigint+delta;
  if total<0 or total>2147483647 then raise exception 'The adjusted stock level is out of range'; end if;
  update public.vendor_products set available_quantity=total::integer,updated_at=now() where id=target;
  insert into public.vendor_inventory_movements(product_id,quantity_delta,reason,created_by)
    values(target,delta,reason,auth.uid());
  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
    values(auth.uid(),'vendor.inventory_adjusted','vendor_products',target::text,
      jsonb_build_object('available_quantity',submission.available_quantity),
      jsonb_build_object('vendor_id',owner_id,'available_quantity',total,'note',reason));
  return total::integer;
end
$$;

revoke all on function public.admin_adjust_vendor_inventory(uuid,integer,text) from public,anon,authenticated;
grant execute on function public.admin_adjust_vendor_inventory(uuid,integer,text) to authenticated;

revoke all on function public.admin_vendor_operational_list(text,uuid,text,integer,integer) from public, anon, authenticated;
revoke all on function public.admin_vendor_product_detail(uuid) from public, anon, authenticated;
revoke all on function public.admin_vendor_order_detail(uuid) from public, anon, authenticated;
revoke all on function public.admin_vendor_support_thread(uuid) from public, anon, authenticated;
revoke all on function public.admin_update_vendor_support(uuid,text,text,text) from public, anon, authenticated;
grant execute on function public.admin_vendor_operational_list(text,uuid,text,integer,integer) to authenticated;
grant execute on function public.admin_vendor_product_detail(uuid) to authenticated;
grant execute on function public.admin_vendor_order_detail(uuid) to authenticated;
grant execute on function public.admin_vendor_support_thread(uuid) to authenticated;
grant execute on function public.admin_update_vendor_support(uuid,text,text,text) to authenticated;

commit;

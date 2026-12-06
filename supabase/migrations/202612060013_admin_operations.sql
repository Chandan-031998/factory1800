insert into public.permissions(code,description) values
('reports.read','View and export operational reports'),('roles.manage','Invite staff and manage role assignments')
on conflict(code) do update set description=excluded.description;
insert into public.role_permissions(role_id,permission_id)
select r.id,p.id from public.roles r cross join public.permissions p where r.code in ('super_admin','admin') and p.code in ('reports.read','roles.manage') on conflict do nothing;
insert into public.role_permissions(role_id,permission_id)
select r.id,p.id from public.roles r cross join public.permissions p where r.code in ('order_manager','marketing_manager','product_manager','inventory_manager') and p.code='reports.read' on conflict do nothing;

create policy profiles_support_read on public.profiles for select to authenticated using ((select public.has_permission('support.manage')));
create policy addresses_support_read on public.addresses for select to authenticated using ((select public.has_permission('support.manage')));
create policy products_inventory_read on public.products for select to authenticated using ((select public.has_permission('inventory.manage')));
create policy variants_inventory_read on public.product_variants for select to authenticated using ((select public.has_permission('inventory.manage')));
create policy inventory_manager_read on public.inventory for select to authenticated using ((select public.has_permission('inventory.manage')));
create policy inventory_transactions_manager_read on public.inventory_transactions for select to authenticated using ((select public.has_permission('inventory.manage')));
create policy reviews_support_manage on public.product_reviews for all to authenticated using ((select public.has_permission('support.manage'))) with check ((select public.has_permission('support.manage')));

create or replace function public.get_my_permissions()
returns text[] language sql stable security definer set search_path='' as $$
  select coalesce(array_agg(distinct p.code order by p.code),'{}')
  from public.user_roles ur join public.role_permissions rp on rp.role_id=ur.role_id
  join public.permissions p on p.id=rp.permission_id where ur.user_id=(select auth.uid());
$$;
revoke all on function public.get_my_permissions() from public;
grant execute on function public.get_my_permissions() to authenticated;

create or replace function public.admin_dashboard(p_from timestamptz default now()-interval '30 days', p_to timestamptz default now())
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
  if not public.is_administrator() and not public.has_permission('orders.manage') and not public.has_permission('catalog.manage') then
    raise exception 'insufficient_privilege' using errcode='42501';
  end if;
  select jsonb_build_object(
    'revenue',coalesce((select sum(total_paise) from public.orders where created_at between p_from and p_to and payment_status in ('authorised','paid') and status<>'cancelled'),0),
    'netSales',coalesce((select sum(total_paise) from public.orders where created_at between p_from and p_to and payment_status in ('authorised','paid') and status<>'cancelled'),0)-coalesce((select sum(amount_paise) from public.refunds where created_at between p_from and p_to and status in ('paid','refunded')),0),
    'orders',coalesce((select jsonb_object_agg(status,total) from (select status::text status,count(*) total from public.orders where created_at between p_from and p_to group by status)s),'{}'::jsonb),
    'totalOrders',(select count(*) from public.orders where created_at between p_from and p_to),
    'customers',(select count(*) from public.profiles),
    'activeProducts',(select count(*) from public.products where status='published'),
    'lowStock',(select count(*) from public.inventory where quantity_on_hand-quantity_reserved between 1 and reorder_level),
    'outOfStock',(select count(*) from public.inventory where quantity_on_hand-quantity_reserved=0),
    'returns',(select count(*) from public.return_requests where created_at between p_from and p_to),
    'refunds',coalesce((select sum(amount_paise) from public.refunds where created_at between p_from and p_to and status in ('paid','refunded')),0),
    'dailySales',coalesce((select jsonb_agg(jsonb_build_object('date',sale_day,'value',sale_value) order by sale_day) from (select date(created_at) as sale_day,sum(total_paise) as sale_value from public.orders where created_at between p_from and p_to and payment_status in ('authorised','paid') and status<>'cancelled' group by date(created_at))d),'[]'::jsonb),
    'monthlyRevenue',coalesce((select jsonb_agg(jsonb_build_object('month',sale_month,'value',sale_value) order by sale_month) from (select date_trunc('month',created_at) as sale_month,sum(total_paise) as sale_value from public.orders where created_at>=p_to-interval '12 months' and created_at<=p_to and payment_status in ('authorised','paid') and status<>'cancelled' group by date_trunc('month',created_at))m),'[]'::jsonb),
    'categorySales',coalesce((select jsonb_agg(jsonb_build_object('name',name,'value',value) order by value desc) from (select c.name,sum(oi.line_total_paise) value from public.order_items oi join public.orders o on o.id=oi.order_id join public.products p on p.id=oi.product_id join public.categories c on c.id=p.category_id where o.created_at between p_from and p_to and o.payment_status in ('authorised','paid') and o.status<>'cancelled' group by c.name limit 8)c),'[]'::jsonb),
    'bestsellers',coalesce((select jsonb_agg(to_jsonb(x)) from (select oi.product_name name,sum(oi.quantity) quantity,sum(oi.line_total_paise) revenue from public.order_items oi join public.orders o on o.id=oi.order_id where o.created_at between p_from and p_to and o.payment_status in ('authorised','paid') and o.status<>'cancelled' group by oi.product_name order by quantity desc limit 8)x),'[]'::jsonb),
    'recentOrders',coalesce((select jsonb_agg(to_jsonb(x)) from (select id,order_number,status,total_paise,created_at from public.orders order by created_at desc limit 8)x),'[]'::jsonb),
    'inventoryAlerts',coalesce((select jsonb_agg(to_jsonb(x)) from (select v.id,v.sku,p.name,greatest(i.quantity_on_hand-i.quantity_reserved,0) available,i.reorder_level from public.inventory i join public.product_variants v on v.id=i.variant_id join public.products p on p.id=v.product_id where i.quantity_on_hand-i.quantity_reserved<=i.reorder_level order by available,v.sku limit 10)x),'[]'::jsonb)
  ) into result;
  return result;
end;$$;
revoke all on function public.admin_dashboard(timestamptz,timestamptz) from public;
grant execute on function public.admin_dashboard(timestamptz,timestamptz) to authenticated;

create or replace function public.adjust_inventory(p_variant_id uuid,p_delta integer,p_reason text,p_type text default 'adjustment')
returns public.inventory language plpgsql security definer set search_path='' as $$
declare current_row public.inventory%rowtype; next_qty integer;
begin
  if not public.is_administrator() and not public.has_permission('inventory.manage') and not public.has_permission('catalog.manage') then raise exception 'insufficient_privilege' using errcode='42501'; end if;
  if p_delta=0 or length(trim(p_reason))<3 or p_type not in ('addition','adjustment','damaged','return') then raise exception 'invalid_adjustment'; end if;
  select * into current_row from public.inventory where variant_id=p_variant_id for update;
  if not found then raise exception 'inventory_not_found'; end if;
  next_qty:=current_row.quantity_on_hand+p_delta;
  if next_qty<current_row.quantity_reserved or next_qty<0 then raise exception 'negative_or_reserved_inventory'; end if;
  update public.inventory set quantity_on_hand=next_qty,updated_at=now() where variant_id=p_variant_id returning * into current_row;
  insert into public.inventory_transactions(variant_id,transaction_type,quantity_delta,note,created_by) values(p_variant_id,p_type,p_delta,trim(p_reason),(select auth.uid()));
  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data) values((select auth.uid()),'inventory.adjust','inventory',p_variant_id,jsonb_build_object('quantity_on_hand',current_row.quantity_on_hand-p_delta),to_jsonb(current_row));
  return current_row;
end;$$;
revoke all on function public.adjust_inventory(uuid,integer,text,text) from public;
grant execute on function public.adjust_inventory(uuid,integer,text,text) to authenticated;

create or replace function public.update_order_status(p_order_id uuid,p_status public.order_status,p_note text default null)
returns public.orders language plpgsql security definer set search_path='' as $$
declare current_row public.orders%rowtype; allowed boolean:=false;
begin
  if not public.is_administrator() and not public.has_permission('orders.manage') then raise exception 'insufficient_privilege' using errcode='42501'; end if;
  select * into current_row from public.orders where id=p_order_id for update;
  allowed:=case current_row.status
    when 'pending' then p_status in ('confirmed','cancelled')
    when 'confirmed' then p_status in ('processing','cancelled')
    when 'processing' then p_status in ('packed','cancelled')
    when 'packed' then p_status in ('shipped','cancelled')
    when 'shipped' then p_status in ('out_for_delivery','delivered')
    when 'out_for_delivery' then p_status='delivered'
    when 'delivered' then p_status='return_requested'
    when 'return_requested' then p_status in ('returned','delivered')
    when 'returned' then p_status='refunded'
    else false end;
  if not allowed then raise exception 'invalid_order_transition'; end if;
  update public.orders set status=p_status,updated_at=now() where id=p_order_id returning * into current_row;
  update public.order_status_history set note=p_note where id=(select id from public.order_status_history where order_id=p_order_id order by created_at desc limit 1);
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data) values((select auth.uid()),'order.status','orders',p_order_id,jsonb_build_object('status',p_status,'note',p_note));
  return current_row;
end;$$;
revoke all on function public.update_order_status(uuid,public.order_status,text) from public;
grant execute on function public.update_order_status(uuid,public.order_status,text) to authenticated;

create or replace function public.audit_admin_change() returns trigger language plpgsql security definer set search_path='' as $$
begin
  if tg_op='INSERT' then insert into public.audit_logs(actor_id,action,table_name,record_id,new_data) values((select auth.uid()),lower(tg_op),tg_table_name,new.id,to_jsonb(new)); return new;
  elsif tg_op='UPDATE' then insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data) values((select auth.uid()),lower(tg_op),tg_table_name,new.id,to_jsonb(old),to_jsonb(new)); return new;
  else insert into public.audit_logs(actor_id,action,table_name,record_id,old_data) values((select auth.uid()),lower(tg_op),tg_table_name,old.id,to_jsonb(old)); return old; end if;
end;$$;

do $$ declare t text; begin
  foreach t in array array['products','product_variants','categories','collections','coupons','promotions','banners','homepage_sections','navigation_menus','content_pages','faqs','support_tickets','product_reviews'] loop
    execute format('drop trigger if exists admin_audit_change on public.%I',t);
    execute format('create trigger admin_audit_change after insert or update or delete on public.%I for each row execute function public.audit_admin_change()',t);
  end loop;
end $$;

create or replace function public.audit_setting_change() returns trigger language plpgsql security definer set search_path='' as $$
begin
  insert into public.audit_logs(actor_id,action,table_name,old_data,new_data) values((select auth.uid()),lower(tg_op),'website_settings',case when tg_op='INSERT' then null else to_jsonb(old) end,case when tg_op='DELETE' then null else to_jsonb(new) end);
  return coalesce(new,old);
end;$$;
drop trigger if exists admin_audit_change on public.website_settings;
create trigger admin_audit_change after insert or update or delete on public.website_settings for each row execute function public.audit_setting_change();

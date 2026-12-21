begin;

create function public.core_shipping_settings(p_change jsonb default null) returns jsonb
language plpgsql security definer set search_path='' as $$
declare config boolean; previous jsonb; saved jsonb; method text;
begin
  if auth.uid() is null or coalesce(auth.jwt()->>'aal','')<>'aal2'
    or not (public.is_administrator() or public.has_permission('settings.manage')) then
    raise exception 'insufficient_privilege' using errcode='42501';
  end if;
  if p_change is not null then
    if jsonb_typeof(p_change)<>'object' or octet_length(p_change::text)>50000 then raise exception 'Invalid shipping settings'; end if;
    perform 1 from public.core_fulfilment_config where singleton for update;
  end if;
  select enabled into config from public.core_fulfilment_config where singleton;
  select jsonb_build_object('enabled',config,
    'cod_enabled',coalesce((select value from public.website_settings where key='cod_eligible'),'false'::jsonb),
    'products',coalesce((select jsonb_agg(p.product_id order by p.product_id) from public.core_fulfilment_products p),'[]'::jsonb),
    'methods',coalesce((select jsonb_agg(jsonb_build_object('code',m.code,'name',m.name,'charge_paise',m.charge_paise,
      'free_threshold_paise',m.free_threshold_paise,'is_active',m.is_active,
      'pins',coalesce((select jsonb_agg(jsonb_build_object('pin',p.pin,'cod_enabled',p.cod_enabled) order by p.pin)
        from public.core_shipping_pins p where p.method_code=m.code),'[]'::jsonb)) order by m.sort_order,m.code)
      from public.shipping_methods m),'[]'::jsonb)) into previous;
  if p_change is null then return previous; end if;
  if p_change->>'kind'='pilot' then
    if jsonb_typeof(p_change->'enabled') is distinct from 'boolean'
      or jsonb_typeof(p_change->'cod_enabled') is distinct from 'boolean'
      or jsonb_typeof(p_change->'products') is distinct from 'array' then raise exception 'Enter pilot settings'; end if;
    -- Validate eligibility at both approval and checkout.
    if (p_change->>'enabled')::boolean and exists(select 1 from jsonb_array_elements_text(p_change->'products') x
      where not exists(select 1 from public.products p where p.id=x::uuid and p.status='published')
      or exists(select 1 from public.catalog_vendor_assignments a where a.product_id=x::uuid and a.ended_at is null))
    then raise exception 'Choose published products with platform-owned inventory'; end if;
    if (p_change->>'enabled')::boolean and (p_change->'products'='[]'::jsonb or not exists(
      select 1 from public.core_shipping_pins p join public.shipping_methods m on m.code=p.method_code
      where m.is_active and (not (p_change->>'cod_enabled')::boolean or p.cod_enabled))) then
      raise exception 'Approve products and configure an active serviceable method before enabling the pilot';
    end if;
    delete from public.core_fulfilment_products;
    insert into public.core_fulfilment_products select distinct x::uuid from jsonb_array_elements_text(p_change->'products') x;
    update public.core_fulfilment_config set enabled=(p_change->>'enabled')::boolean where singleton;
    update public.website_settings set value=p_change->'cod_enabled' where key='cod_eligible';
  elsif p_change->>'kind'='method' then
    method:=p_change->>'code';
    if jsonb_typeof(p_change->'is_active') is distinct from 'boolean'
      or jsonb_typeof(p_change->'pins') is distinct from 'array'
      or exists(select 1 from jsonb_array_elements(p_change->'pins') e
        where coalesce(e->>'pin','') !~ '^[1-9][0-9]{5}$' or jsonb_typeof(e->'cod_enabled') is distinct from 'boolean')
    then raise exception 'Enter valid delivery method and PIN settings'; end if;
    update public.shipping_methods set charge_paise=(p_change->>'charge_paise')::integer,
      free_threshold_paise=(p_change->>'free_threshold_paise')::integer,is_active=(p_change->>'is_active')::boolean,
      updated_at=now() where code=method;
    if not found then raise exception 'Delivery method unavailable'; end if;
    delete from public.core_shipping_pins where method_code=method;
    insert into public.core_shipping_pins(method_code,pin,cod_enabled)
      select method,e->>'pin',(e->>'cod_enabled')::boolean from jsonb_array_elements(p_change->'pins') e;
  else raise exception 'Unknown shipping configuration action';
  end if;
  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
    values(auth.uid(),'core.shipping_settings','shipping_methods',coalesce(method,'pilot'),previous,p_change);
  saved:=public.core_shipping_settings(null);
  return saved;
end
$$;

-- The public COD setting is written through the same AAL2 configuration route.
create policy core_shipping_cod_insert on public.website_settings as restrictive for insert to authenticated
  with check (key<>'cod_eligible');
create policy core_shipping_cod_update on public.website_settings as restrictive for update to authenticated
  using (key<>'cod_eligible') with check (key<>'cod_eligible');
create policy core_shipping_cod_delete on public.website_settings as restrictive for delete to authenticated
  using (key<>'cod_eligible');

revoke insert,update,delete on public.shipping_methods from public,anon,authenticated;
revoke all on function public.core_shipping_settings(jsonb) from public,anon,authenticated;
grant execute on function public.core_shipping_settings(jsonb) to authenticated;

-- Keep legacy checkout entry points and reject a pilot order if configuration changed since quoting.
create or replace function public.core_enrol_fulfilment_order() returns trigger
language plpgsql security definer set search_path='' as $$
declare pilot boolean; method public.shipping_methods%rowtype;
begin
  if new.checkout_intent is null then return new; end if;
  select enabled into pilot from public.core_fulfilment_config where singleton for share;
  if not pilot then return new; end if;
  select * into method from public.shipping_methods where code=new.delivery_method and is_active;
  if not found or not exists (
    select 1 from public.core_shipping_pins p where p.method_code=new.delivery_method and p.pin=new.shipping_address->>'postal_code'
      and (new.payment_method<>'cod' or p.cod_enabled)
  ) then raise exception 'Delivery is unavailable for this PIN and payment method'; end if;
  if new.payment_method='cod' and not exists(select 1 from public.website_settings where key='cod_eligible' and value='true'::jsonb) then
    raise exception 'Cash on Delivery is unavailable';
  end if;
  if new.shipping_paise <> (case when method.free_threshold_paise is not null and
    new.subtotal_paise-new.discount_paise>=method.free_threshold_paise then 0 else method.charge_paise end)
  then raise exception 'checkout_quote_changed' using errcode='PT409'; end if;
  if exists (
    select 1 from jsonb_array_elements(new.checkout_intent#>'{terms,items}') i
    where i->>'fulfilment_owner' is distinct from 'platform'
      or not exists (select 1 from public.core_fulfilment_products p where p.product_id=(i->>'product_id')::uuid)
  ) then raise exception 'This cart contains products outside the platform delivery pilot'; end if;
  insert into public.core_fulfilments(order_id) values(new.id);
  return new;
end
$$;

create function public.core_customer_fulfilment_stage(o public.orders) returns text
language sql stable security definer set search_path='' as $$
  select case milestone when 'preparing' then 'processing' when 'awaiting_inspection' then 'processing'
    when 'inspection_failed' then 'processing' when 'ready_to_pack' then 'processing' else milestone end
  from public.core_fulfilment_stage(o) milestone
$$;

create function public.my_core_order_progress(targets uuid[]) returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_object_agg(o.id,jsonb_build_object('stage',public.core_customer_fulfilment_stage(o),
    'can_cancel',o.status in ('confirmed','processing','packed') and o.payment_status='pending' and not exists(
      select 1 from public.shipments s where s.order_id=o.id and s.shipped_at is not null))),'{}'::jsonb)
  from public.orders o join public.core_fulfilments f on f.order_id=o.id
  where o.user_id=auth.uid() and o.id=any(targets)
$$;

create function public.core_history_visible(target uuid) returns boolean
language sql stable security definer set search_path='' as $$
  select public.core_can_manage_orders() or not exists(select 1 from public.core_fulfilments where order_id=target)
$$;

create policy core_history_private on public.order_status_history as restrictive for select to authenticated
  using (public.core_history_visible(order_id));

revoke all on function public.core_customer_fulfilment_stage(public.orders),public.my_core_order_progress(uuid[]),
  public.core_history_visible(uuid) from public,anon,authenticated;
grant execute on function public.my_core_order_progress(uuid[]),public.core_history_visible(uuid) to authenticated;

create or replace function public.track_my_order(p_order_number text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
  select jsonb_build_object('order',to_jsonb(o),
    'history',coalesce((select jsonb_agg(jsonb_build_object('id',h.id,'order_id',h.order_id,'from_status',h.from_status,'to_status',h.to_status,'created_at',h.created_at)
      order by h.created_at) from public.order_status_history h where h.order_id=o.id),'[]'::jsonb),
    'shipments',coalesce((select jsonb_agg(to_jsonb(s) order by s.created_at) from public.shipments s
      where s.order_id=o.id and s.package_id is null),'[]'::jsonb),
    'vendor_shipments',public.my_catalog_order_shipments(o.id),
    'platform_stage',case when f.order_id is not null then public.core_customer_fulfilment_stage(o) end,
    'platform_packages',coalesce((select jsonb_agg(jsonb_build_object(
      'id',s.id,'reference',p.id,'courier',s.provider,'tracking_number',s.tracking_number,'tracking_url',s.tracking_url,
      'status',s.manual_status,'estimated',s.estimated_delivery_date,'shipped_at',s.shipped_at,'delivered_at',s.delivered_at,
      'items',(select jsonb_agg(jsonb_build_object('product',i.product_name,'variant',i.variant_name,'quantity',pi.quantity)
        order by i.product_name,i.id) from public.core_package_items pi join public.order_items i on i.id=pi.item_id
        where pi.package_id=p.id)) order by p.packed_at,p.id)
      from public.core_packages p join public.shipments s on s.package_id=p.id
      where p.order_id=o.id and p.voided_at is null),'[]'::jsonb))
    into result from public.orders o left join public.core_fulfilments f on f.order_id=o.id
    where o.order_number=p_order_number and o.user_id=auth.uid();
  if result is null then raise exception 'order_not_found'; end if;
  return result;
end
$$;

commit;

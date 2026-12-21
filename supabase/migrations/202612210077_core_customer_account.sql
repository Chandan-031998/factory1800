begin;

create function public.manage_my_address(operation text,target uuid default null,details jsonb default null)
returns public.addresses language plpgsql security definer set search_path='' as $$
declare
  owner uuid:=auth.uid();
  entry public.addresses;
  normalized jsonb;
  address_label text;
  make_default boolean;
begin
  if owner is null then raise exception 'Authentication required' using errcode='42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended('storefront.addresses:'||owner,0));
  if target is not null then
    select * into entry from public.addresses where id=target and user_id=owner for update;
    if not found then raise exception 'Address unavailable'; end if;
  end if;
  case operation
    when 'save' then
      normalized:=public.core_normalize_checkout_address(details);
      address_label:=coalesce(nullif(btrim(details->>'label'),''),'Home');
      if length(address_label)>80 then raise exception 'Address label is too long'; end if;
      make_default:=coalesce((details->>'is_default')::boolean,false) or coalesce(entry.is_default,false)
        or not exists(select 1 from public.addresses where user_id=owner and is_default);
      if make_default then
        update public.addresses set is_default=false where user_id=owner and is_default and id is distinct from target;
      end if;
      if target is null then
        insert into public.addresses(user_id,label,recipient_name,phone,line1,line2,city,state,postal_code,country_code,is_default)
          values(owner,address_label,normalized->>'recipient_name',normalized->>'phone',normalized->>'line1',normalized->>'line2',
            normalized->>'city',normalized->>'state',normalized->>'postal_code','IN',make_default)
          returning * into entry;
      else
        update public.addresses set label=address_label,recipient_name=normalized->>'recipient_name',
          phone=normalized->>'phone',line1=normalized->>'line1',line2=normalized->>'line2',city=normalized->>'city',
          state=normalized->>'state',postal_code=normalized->>'postal_code',country_code='IN',is_default=make_default
          where id=target returning * into entry;
      end if;
    when 'make_default' then
      if target is null then raise exception 'Address unavailable'; end if;
      update public.addresses set is_default=false where user_id=owner and is_default and id<>target;
      update public.addresses set is_default=true where id=target returning * into entry;
    when 'delete' then
      if target is null then raise exception 'Address unavailable'; end if;
      delete from public.addresses where id=target;
      if entry.is_default then
        update public.addresses set is_default=true where id=(
          select id from public.addresses where user_id=owner order by created_at,id limit 1
        );
      end if;
    else raise exception 'Unknown address action';
  end case;
  return entry;
end
$$;

revoke insert,update,delete on public.addresses from public,anon,authenticated;
revoke all on function public.manage_my_address(text,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.manage_my_address(text,uuid,jsonb) to authenticated;

create function public.my_storefront_order_detail(target uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
  sale public.orders;
  buyer uuid:=auth.uid();
  tracking jsonb;
  progress jsonb;
begin
  select * into sale from public.orders where id=target and user_id=buyer;
  if not found then raise exception 'Order unavailable'; end if;
  tracking:=public.track_my_order(sale.order_number)-'order';
  tracking:=jsonb_set(tracking,'{shipments}',coalesce((select jsonb_agg(jsonb_build_object(
    'id',s.id,'status',s.status,'provider',s.provider,'tracking_number',s.tracking_number,
    'tracking_url',s.tracking_url,'estimated_delivery_date',s.estimated_delivery_date) order by s.created_at,s.id)
    from public.shipments s where s.order_id=target and s.package_id is null),'[]'::jsonb));
  progress:=public.my_core_order_progress(array[target])->target::text;
  return jsonb_build_object(
    'id',sale.id,'number',sale.order_number,'status',sale.status,'created_at',sale.created_at,
    'payment_method',sale.payment_method,'payment_status',sale.payment_status,'shipping_address',sale.shipping_address,
    'subtotal_paise',sale.subtotal_paise,'discount_paise',sale.discount_paise,'tax_paise',sale.tax_paise,
    'shipping_paise',sale.shipping_paise,'total_paise',sale.total_paise,'tracking',tracking,
    'can_cancel',coalesce((progress->>'can_cancel')::boolean,
      sale.status in ('confirmed','processing') and sale.payment_status not in ('authorised','paid','partially_refunded')
      and sale.inventory_committed_at is null and not exists (
        select 1 from public.shipments s where s.order_id=target and s.shipped_at is not null)),
    'return_items',public.core_return_options(target),
    'can_request_return',sale.status='delivered' and public.commerce_setting_int('return_window_days',0)>0 and
      coalesce((select max(created_at) from public.order_status_history where order_id=target and to_status='delivered'),
        sale.updated_at)+make_interval(days=>public.commerce_setting_int('return_window_days',0))>=now(),
    'items',coalesce((select jsonb_agg(jsonb_build_object(
      'id',i.id,'name',i.product_name,'variant',i.variant_name,'sku',i.sku,'original_quantity',i.quantity,
      'active_quantity',case when i.cancelled_at is not null or sale.status='cancelled' then 0 else i.quantity-coalesce(c.quantity,0) end,
      'unit_price_paise',i.unit_price_paise,'discount_paise',i.discount_paise,'line_total_paise',i.line_total_paise,
      'image_path',i.product_snapshot->>'image_path') order by i.id)
      from public.order_items i left join public.core_item_cancellations c on c.item_id=i.id where i.order_id=target),'[]'::jsonb));
end
$$;
revoke all on function public.my_storefront_order_detail(uuid) from public,anon,authenticated;
grant execute on function public.my_storefront_order_detail(uuid) to authenticated;
commit;

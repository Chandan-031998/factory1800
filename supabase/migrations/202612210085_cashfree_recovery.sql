begin;

alter table public.cashfree_intents add column create_started_at timestamptz;

create function public.cashfree_checkout_eligible(buyer uuid, method text) returns boolean
language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.cashfree_settings where singleton and enabled)
    and exists(select 1 from public.shipping_methods where code=method and is_active)
    and exists(select 1 from public.core_shipping_pins where method_code=method)
    and exists(select 1 from public.carts c join public.cart_items ci on ci.cart_id=c.id
      where c.user_id=buyer and c.status='active')
    and not exists(select 1 from public.carts c join public.cart_items ci on ci.cart_id=c.id
      join public.product_variants v on v.id=ci.variant_id
      where c.user_id=buyer and c.status='active' and (
        not exists(select 1 from public.core_fulfilment_products p where p.product_id=v.product_id) or
        exists(select 1 from public.catalog_vendor_assignments a where a.product_id=v.product_id and a.ended_at is null)
      ))
$$;

create function public.cashfree_mark_provider_create(target uuid) returns void
language plpgsql security definer set search_path='' as $$
declare o public.orders;
begin
  select * into strict o from public.orders where id=target for update;
  if o.status<>'pending' or o.expires_at<=now() then raise exception 'Payment hold expired' using errcode='PT409'; end if;
  update public.cashfree_intents set create_started_at=coalesce(create_started_at,now())
    where order_id=target and state='pending' and provider_id is null;
  if not found then raise exception 'Payment cannot be started' using errcode='PT409'; end if;
end
$$;

create function public.cashfree_note_missing_provider(merchant text) returns text
language plpgsql security definer set search_path='' as $$
declare o public.orders; i public.cashfree_intents;
begin
  select * into i from public.cashfree_intents where merchant_id=merchant;
  if not found then return 'unknown'; end if;
  select * into strict o from public.orders where id=i.order_id for update;
  select * into strict i from public.cashfree_intents where order_id=o.id for update;
  update public.cashfree_intents set last_checked_at=now() where order_id=o.id;
  if i.state<>'pending' or o.expires_at>now() then return i.state; end if;
  if i.create_started_at is not null or i.provider_id is not null then
    insert into public.cashfree_exceptions(merchant_id,reference,kind,order_id)
      values(merchant,'order','provider_order_unconfirmed',o.id) on conflict do nothing;
    return i.state;
  end if;
  perform public.core_move_order_inventory(o.id,false);
  update public.cashfree_intents set state='expired' where order_id=o.id;
  update public.orders set status='cancelled',payment_status='failed',inventory_released_at=now() where id=o.id;
  insert into public.notifications(user_id,type,title,body,data)
    values(o.user_id,'order.cancelled','Payment window closed','Your unpaid order was closed and stock was released.',
      jsonb_build_object('order_id',o.id));
  return 'expired';
end
$$;

revoke all on function public.cashfree_checkout_eligible(uuid,text),public.cashfree_mark_provider_create(uuid),
  public.cashfree_note_missing_provider(text) from public,anon,authenticated;
grant execute on function public.cashfree_checkout_eligible(uuid,text),public.cashfree_mark_provider_create(uuid),
  public.cashfree_note_missing_provider(text) to service_role;
commit;

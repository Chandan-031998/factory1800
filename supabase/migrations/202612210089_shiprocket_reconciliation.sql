begin;

-- Store one sanitized carrier notice before making the second authenticated provider read.
create table public.shiprocket_inbox (
  awb text not null,
  provider_order text not null,
  occurred_at timestamptz not null,
  provider_status integer not null,
  processed_at timestamptz,
  primary key(awb,provider_order,occurred_at,provider_status)
);
alter table public.shiprocket_inbox enable row level security;
revoke all on public.shiprocket_inbox from public,anon,authenticated;
grant select,insert,update on public.shiprocket_inbox to service_role;

create function public.shiprocket_checkout_context(buyer uuid, method text, destination text, cod boolean)
returns jsonb language sql stable security definer set search_path='' as $$
  select jsonb_build_object('pickup',s.pickup_pin,'grams',s.estimated_grams,'cod',s.cod,
    'allowed',exists(select 1 from public.core_shipping_pins p where p.method_code=method
      and p.pin=destination and (not cod or p.cod_enabled)))
  from public.shiprocket_settings s
  where s.enabled and s.mode='advisory' and method=any(s.methods) and s.pickup_pin<>''
    and exists(select 1 from public.carts c join public.cart_items ci on ci.cart_id=c.id
      where c.user_id=buyer and c.status='active')
    and not exists(select 1 from public.carts c join public.cart_items ci on ci.cart_id=c.id
      join public.product_variants v on v.id=ci.variant_id
      where c.user_id=buyer and c.status='active' and (
      not exists(select 1 from public.core_fulfilment_products p where p.product_id=v.product_id)
      or exists(select 1 from public.catalog_vendor_assignments a where a.product_id=v.product_id and a.ended_at is null)))
$$;

create function public.shiprocket_confirm_cancellation(target uuid,external_id text) returns void
language plpgsql security definer set search_path='' as $$
declare s public.shipments;
begin
  select * into strict s from public.shipments where id=target;
  perform 1 from public.orders where id=s.order_id for update;
  if exists(select 1 from public.shipments where id=target and shipped_at is not null)
    then raise exception 'Fulfilment already handed over'; end if;
  update public.core_shipment_provider_records set booking_state='cancelled',provider_status='cancelled',
    confirmed_tracking_at=now(),provider_occurred_at=now(),exception=null
    where shipment_id=target and provider_code='shiprocket' and provider_shipment_reference=external_id
      and booking_state in ('booked','cancellation_pending','cancelled')
      and provider_status not in ('handed_over','in_transit','out_for_delivery','delivery_exception','delivered','rto_initiated','returned_to_origin');
  if not found then raise exception 'Carrier identity mismatch'; end if;
  update public.shipments set manual_status='cancelled' where id=target;
end
$$;

create function public.shiprocket_set_tracking_url(target uuid,url text) returns void
language plpgsql security definer set search_path='' as $$
begin
  if url is null or length(url)>500 or url !~ '^https://([a-zA-Z0-9-]+\.)*shiprocket\.(co|in)/' then return; end if;
  perform set_config('fact18.shiprocket_apply','true',true);
  update public.shipments s set tracking_url=url where s.id=target
    and exists(select 1 from public.core_shipment_provider_records r where r.shipment_id=s.id
    and r.provider_code='shiprocket' and r.confirmed_tracking_at is not null);
  perform set_config('fact18.shiprocket_apply','false',true);
end
$$;

create function public.shiprocket_exceptions() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if not (public.core_can_manage_orders() or (
    coalesce(auth.jwt()->>'aal'='aal2',false) and public.has_permission('support.manage')
  )) then raise exception 'Insufficient carrier access' using errcode='42501'; end if;
  return jsonb_build_object('parcels',coalesce((select jsonb_agg(to_jsonb(q)) from (
    select o.id order_id,o.order_number,s.package_id,s.provider courier,r.awb,r.provider_status,r.exception,r.provider_occurred_at
    from public.core_shipment_provider_records r join public.shipments s on s.id=r.shipment_id
    join public.orders o on o.id=s.order_id where r.provider_code='shiprocket' and r.exception is not null
    order by r.provider_occurred_at desc nulls first limit 50) q),'[]'::jsonb),
    'unmatched', (select count(*) from public.shiprocket_inbox i where not exists(
      select 1 from public.core_shipment_provider_records p where p.awb=i.awb and p.external_order_id=i.provider_order)));
end
$$;

create table public.shiprocket_cod_remittances (
  awb text not null,
  reference text not null,
  shipment_id uuid references public.shipments(id),
  expected_paise integer,
  reconciliation_status text not null default 'unmatched_awb',
  collected_paise integer not null check(collected_paise>=0),
  remitted_paise integer not null check(remitted_paise>=0),
  charges_paise integer not null check(charges_paise>=0),
  remitted_on date not null,
  recorded_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  primary key(awb,reference)
);
alter table public.shiprocket_cod_remittances enable row level security;
revoke all on public.shiprocket_cod_remittances from public,anon,authenticated;

create function public.shiprocket_remittance(actor uuid, row_data jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare r public.core_shipment_provider_records; existing public.shiprocket_cod_remittances; state text;
  awb_input text:=trim(row_data->>'awb'); ref text:=trim(row_data->>'reference');
  collected integer:=(row_data->>'collected')::integer; remitted integer:=(row_data->>'remitted')::integer;
  charges integer:=(row_data->>'charges')::integer; paid_on date:=(row_data->>'date')::date; cumulative bigint;
begin
  if not exists(select 1 from public.shiprocket_settings where cod_reconciliation) or actor is null
    then raise exception 'COD reconciliation disabled'; end if;
  if awb_input !~ '^[A-Za-z0-9-]{3,70}$' or length(coalesce(ref,'')) not between 4 and 180
    or paid_on is null or paid_on>current_date then raise exception 'Invalid remittance evidence'; end if;
  perform pg_advisory_xact_lock(hashtextextended(awb_input,82));
  select * into r from public.core_shipment_provider_records where awb=awb_input and provider_code='shiprocket' and cod_expected_paise>0;
  select * into existing from public.shiprocket_cod_remittances where awb=awb_input and reference=ref;
  if found and (existing.collected_paise,existing.remitted_paise,existing.charges_paise,existing.remitted_on)
    is distinct from (collected,remitted,charges,paid_on) then raise exception 'Conflicting remittance reference'; end if;
  insert into public.shiprocket_cod_remittances(awb,reference,shipment_id,expected_paise,collected_paise,remitted_paise,
    charges_paise,remitted_on,recorded_by) values(awb_input,ref,r.shipment_id,r.cod_expected_paise,collected,remitted,charges,paid_on,actor)
    on conflict do nothing;
  select coalesce(sum(remitted_paise::bigint+charges_paise),0) into cumulative
    from public.shiprocket_cod_remittances where awb=awb_input;
  state:=case when r.shipment_id is null then 'unmatched_awb'
    when r.provider_status in ('returned_to_origin','rto_initiated') then 'rto_review'
    when collected=0 then 'missing_collection'
    when collected<r.cod_expected_paise then 'short_collection'
    when collected>r.cod_expected_paise or cumulative>collected then 'amount_mismatch'
    when cumulative<collected then 'partial_remittance'
    else 'matched' end;
  update public.shiprocket_cod_remittances set reconciliation_status=state,
    shipment_id=coalesce(r.shipment_id,shipment_id),expected_paise=coalesce(r.cod_expected_paise,expected_paise)
    where awb=awb_input and reference=ref;
  return jsonb_build_object('status',state,'expected_paise',r.cod_expected_paise,'shipment_id',r.shipment_id,
    'order_id',(select order_id from public.shipments where id=r.shipment_id),'applied_total_paise',cumulative);
end
$$;

revoke all on function public.shiprocket_checkout_context(uuid,text,text,boolean),
  public.shiprocket_confirm_cancellation(uuid,text),public.shiprocket_set_tracking_url(uuid,text),
  public.shiprocket_exceptions(),public.shiprocket_remittance(uuid,jsonb) from public,anon,authenticated;
grant execute on function public.shiprocket_exceptions() to authenticated;
grant select on public.shiprocket_cod_remittances to service_role;
grant execute on function public.shiprocket_checkout_context(uuid,text,text,boolean),public.shiprocket_confirm_cancellation(uuid,text),
  public.shiprocket_set_tracking_url(uuid,text),public.shiprocket_remittance(uuid,jsonb) to service_role;
commit;

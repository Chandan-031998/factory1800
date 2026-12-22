begin;

update public.shiprocket_settings set enabled=false,booking=false,reverse_enabled=false,
  cod_reconciliation=false,manual_fallback=true,mode='manual';
update public.website_settings set value='false'::jsonb where key='cod_eligible';

-- Retain historical rows and functions for maintenance. Remove every application grant.
do $$
declare routine regprocedure; relation regclass;
begin
  for routine in select p.oid::regprocedure from pg_catalog.pg_proc p
    join pg_catalog.pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname like 'shiprocket\_%' escape '\'
  loop
    execute format('revoke all on function %s from public,anon,authenticated,service_role',routine);
  end loop;
  foreach relation in array array[
    'public.shiprocket_settings'::regclass,'public.shiprocket_operations'::regclass,
    'public.shiprocket_inbox'::regclass,'public.shiprocket_unmatched_events'::regclass,
    'public.shiprocket_cod_remittances'::regclass,'public.shiprocket_reverse_bookings'::regclass,
    'public.shiprocket_rto_inspections'::regclass,'public.core_shipment_provider_records'::regclass,
    'public.core_shipment_provider_events'::regclass
  ] loop
    execute format('revoke all on table %s from public,anon,authenticated,service_role',relation);
  end loop;
end
$$;
revoke all on sequence public.shiprocket_merchant_reference from public,anon,authenticated,service_role;

-- Legacy provider evidence remains a hold until evidence establishes the booking was cancelled.
-- Disabling the integration itself does not modify any record's lifecycle.
create or replace function public.shiprocket_guard_fallback() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if tg_table_name='orders' then
    if new.status='cancelled' and new.status<>old.status and exists(
      select 1 from public.core_shipment_provider_records r join public.shipments s on s.id=r.shipment_id
      where s.order_id=old.id and r.provider_code='shiprocket' and r.booking_state is distinct from 'cancelled'
    ) then raise exception 'Review the historical booking before cancelling this order'; end if;
  elsif tg_table_name='core_packages' then
    if new.voided_at is not null and old.voided_at is null and exists(
      select 1 from public.core_shipment_provider_records r join public.shipments s on s.id=r.shipment_id
      where s.package_id=old.id and r.provider_code='shiprocket' and r.booking_state is distinct from 'cancelled'
    ) then raise exception 'Review the historical booking before replacing this parcel'; end if;
  elsif exists(select 1 from public.core_shipment_provider_records r where r.shipment_id=old.id and r.provider_code='shiprocket') then
    if (new.provider,new.tracking_number,new.tracking_url) is distinct from (old.provider,old.tracking_number,old.tracking_url)
      or (old.shipped_at is null and new.shipped_at is not null)
    then raise exception 'Historical booking requires reconciliation'; end if;
  end if;
  return new;
end
$$;
drop trigger shiprocket_guard_shipment on public.shipments;
create trigger shiprocket_guard_shipment before update on public.shipments
  for each row execute function public.shiprocket_guard_fallback();

-- The preexisting refund and reverse-pickup guards remain active for historical records.
create function public.core_historical_delivery_holds() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if not public.is_administrator() or not coalesce(auth.jwt()->>'aal'='aal2',false) then
    raise exception 'Administrator MFA required' using errcode='42501';
  end if;
  return jsonb_build_object('forward',(select count(*) from public.core_shipment_provider_records r
    join public.shipments s on s.id=r.shipment_id where r.provider_code='shiprocket'
      and r.booking_state is distinct from 'cancelled'
      and s.manual_status is distinct from 'delivered' and s.manual_status is distinct from 'returned_to_origin'),
    'reverse',(select count(*) from public.shiprocket_reverse_bookings b
      join public.return_requests r on r.id=b.return_id where r.status in ('requested','approved')));
end
$$;
revoke all on function public.core_historical_delivery_holds() from public,anon,authenticated,service_role;
grant execute on function public.core_historical_delivery_holds() to authenticated;
commit;

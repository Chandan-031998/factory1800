begin;

-- Order-level refunds can only be sent when the provider capture is unambiguous.
create function public.cashfree_assert_refundable_capture(target uuid, capture uuid) returns void
language plpgsql stable security definer set search_path='' as $$
begin
  if not exists(select 1 from public.cashfree_intents i join public.payments p on p.id=i.accepted_payment_id
    where i.order_id=target and i.state='paid' and p.id=capture and p.order_id=target and p.provider='cashfree' and p.status='paid')
  then raise exception 'Verified Cashfree capture required' using errcode='PT409'; end if;
  if exists(select 1 from public.payments p where p.order_id=target and p.provider='cashfree'
      and p.id<>capture and p.status in ('paid','partially_refunded','refunded'))
    or exists(select 1 from public.cashfree_exceptions e where e.order_id=target and e.kind in (
      'provider_identity_mismatch','order_amount_or_currency_mismatch','payment_identity_mismatch','currency_mismatch',
      'amount_mismatch','order_requires_reconciliation','additional_capture','late_capture','unexpected_order_state',
      'reservation_missing','refund_mismatch','unexpected_refund_completion'))
  then raise exception 'Reconcile Cashfree capture evidence before requesting a refund' using errcode='PT409'; end if;
end
$$;

create function public.cashfree_guard_refund_capture() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  perform public.cashfree_assert_refundable_capture(new.order_id,new.payment_id);
  return new;
end
$$;
create trigger cashfree_guard_refund_capture before insert on public.cashfree_refund_requests
  for each row execute function public.cashfree_guard_refund_capture();

create function public.cashfree_assert_refund_submission(target uuid) returns void
language plpgsql security definer set search_path='' as $$
declare r public.cashfree_refund_requests;
begin
  select * into strict r from public.cashfree_refund_requests where id=target;
  perform 1 from public.orders where id=r.order_id for update;
  select * into strict r from public.cashfree_refund_requests where id=target;
  if r.state<>'requested' then raise exception 'Refund already has a provider outcome' using errcode='PT409'; end if;
  perform public.cashfree_assert_refundable_capture(r.order_id,r.payment_id);
end
$$;

-- The Phase 2B void operation used to clear the parcel reference. Keep existing history
-- on a managed parcel, including a retired booking whose cancellation is already established.
create function public.core_preserve_voided_parcel_tracking() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if old.shipped_at is null and new.manual_status='cancelled'
    and new.tracking_number is null and new.tracking_url is null
    and exists(select 1 from public.core_packages p where p.id=old.package_id and p.voided_at is not null)
    and (exists(select 1 from public.core_manual_shipment_details d where d.shipment_id=old.id)
      or exists(select 1 from public.core_shipment_provider_records r where r.shipment_id=old.id and r.booking_state='cancelled'))
  then
    new.tracking_number:=old.tracking_number;
    new.tracking_url:=old.tracking_url;
  end if;
  return new;
end
$$;
create trigger core_preserve_voided_parcel_tracking before update on public.shipments
  for each row execute function public.core_preserve_voided_parcel_tracking();

revoke all on function public.cashfree_assert_refundable_capture(uuid,uuid),public.cashfree_guard_refund_capture(),
  public.cashfree_assert_refund_submission(uuid),public.core_preserve_voided_parcel_tracking()
  from public,anon,authenticated,service_role;
grant execute on function public.cashfree_assert_refund_submission(uuid) to service_role;
commit;
